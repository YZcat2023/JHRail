#!/usr/bin/env python3
r"""Convert MSTS shape files (.s, binary or text, compressed or not) to glTF 2.0 (.glb).

    python tools/msts2glb.py D:\trainset\CNPC_25K\YZ25K.s -o <outdir>

One .glb per distance level (LOD): <Name>.glb for LOD 0, <Name>_LOD<k>.glb for the
rest.  Textures (.ace) are decoded to PNG, embedded in the .glb and also written
to <outdir>/textures/.  Geometry is baked from the MSTS part matrices, so each
LOD becomes a set of nodes, one node per material group.
"""
from __future__ import annotations

import argparse
import json
import struct
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import msts_ace  # noqa: E402

try:
    from simisa import shape as msts_shape
except ImportError:  # pragma: no cover
    sys.exit("simisa is required: pip install simisa")

ALPHA_HINTS = ("alph", "alpha", "trans")


# ------------------------------------------------------------------ geometry

def part_matrix(shape, matrix_index: int) -> np.ndarray:
    """4x3 matrix in MSTS row-vector convention: p' = x*A + y*B + z*C + D."""
    m = shape.matrices[matrix_index]
    return np.array([[m.ax, m.ay, m.az],
                     [m.bx, m.by, m.bz],
                     [m.cx, m.cy, m.cz],
                     [m.dx, m.dy, m.dz]], dtype=np.float64)


def normal_matrix(lin: np.ndarray) -> np.ndarray:
    try:
        return np.linalg.inv(lin).T
    except np.linalg.LinAlgError:
        return np.eye(3)


def lod_groups(shape, level) -> dict[int, dict]:
    """Triangles of one distance level grouped by prim_state index."""
    points = np.array([[p.x, p.y, p.z] for p in shape.points], dtype=np.float64)
    normals = np.array([[n.x, n.y, n.z] for n in shape.normals], dtype=np.float64)
    uvs = np.array([[u.u, u.v] for u in shape.uv_points], dtype=np.float64)
    groups: dict[int, dict] = {}

    for so in level.sub_objects:
        index_matrix = {}
        for vs in so.vertex_sets:
            state = shape.vtx_states[vs.vtx_state]
            mat = part_matrix(shape, state.matrix_index)
            for i in range(vs.vtx_start_index, vs.vtx_start_index + vs.vtx_count):
                index_matrix[i] = mat
        for p in so.primitives:
            g = groups.setdefault(p.prim_state_index,
                                  {"pos": [], "nrm": [], "uv": [], "idx": [], "map": {}})
            for tri in p.indexed_trilist.vertex_idxs:
                for vi in (tri.vertex1_index, tri.vertex2_index, tri.vertex3_index):
                    vert = so.vertices[vi]
                    key = (vert.point_index, vert.normal_index,
                           vert.vertex_uvs[0] if vert.vertex_uvs else -1)
                    got = g["map"].get(key)
                    if got is None:
                        mat = index_matrix.get(vi)
                        if mat is None:
                            mat = np.array([[1, 0, 0], [0, 1, 0], [0, 0, 1], [0, 0, 0]], float)
                        world = mat[:3] @ points[vert.point_index] + mat[3]
                        n_world = normal_matrix(mat[:3]) @ normals[vert.normal_index]
                        ln = float(np.linalg.norm(n_world))
                        if ln > 1e-9:
                            n_world = n_world / ln
                        got = len(g["pos"])
                        g["pos"].append(world)
                        g["nrm"].append(n_world)
                        g["uv"].append(list(uvs[vert.vertex_uvs[0]]) if vert.vertex_uvs else [0.0, 0.0])
                        g["map"][key] = got
                    g["idx"].append(got)
    return groups


def texture_for(shape, prim_state) -> str | None:
    if not prim_state.texture_indices:
        return None
    ti = prim_state.texture_indices[0]
    if ti < 0 or ti >= len(shape.textures):
        return None
    image_index = shape.textures[ti].image_index
    if image_index < 0 or image_index >= len(shape.images):
        return None
    return shape.images[image_index]


# ---------------------------------------------------------------------- glb

class GlbBuilder:
    def __init__(self):
        self.bin = bytearray()
        self.views: list[dict] = []
        self.accessors: list[dict] = []
        self.images: list[dict] = []
        self.textures: list[dict] = []
        self.materials: list[dict] = []
        self.meshes: list[dict] = []
        self.nodes: list[dict] = []
        self.tex_cache: dict[str, int] = {}

    def view(self, data: bytes, target: int | None) -> int:
        while len(self.bin) % 4:
            self.bin += b"\0"
        off = len(self.bin)
        self.bin += data
        v = {"buffer": 0, "byteOffset": off, "byteLength": len(data)}
        if target:
            v["target"] = target
        self.views.append(v)
        return len(self.views) - 1

    def accessor(self, view, comp, count, acc_type, bounds=None) -> int:
        a = {"bufferView": view, "componentType": comp, "count": count, "type": acc_type}
        if bounds:
            a["min"], a["max"] = bounds
        self.accessors.append(a)
        return len(self.accessors) - 1

    def texture(self, name: str, rgba) -> int:
        key = name.lower()
        if key in self.tex_cache:
            return self.tex_cache[key]
        png = msts_ace.encode_png(rgba)
        v = self.view(png, None)
        self.images.append({"bufferView": v, "mimeType": "image/png",
                            "name": Path(name).stem})
        self.textures.append({"source": len(self.images) - 1, "sampler": 0})
        self.tex_cache[key] = len(self.textures) - 1
        return self.tex_cache[key]

    def finish(self, name: str) -> bytes:
        root_children = list(range(len(self.nodes)))
        self.nodes.append({"name": name, "children": root_children})
        doc = {
            "asset": {"version": "2.0", "generator": "JHRail msts2glb"},
            "scene": 0,
            "scenes": [{"nodes": [len(self.nodes) - 1]}],
            "nodes": self.nodes,
            "meshes": self.meshes,
            "materials": self.materials,
            "accessors": self.accessors,
            "bufferViews": self.views,
            "buffers": [{"byteLength": len(self.bin)}],
        }
        if self.images:
            doc["images"] = self.images
            doc["textures"] = self.textures
            doc["samplers"] = [{"magFilter": 9729, "minFilter": 9987,
                                "wrapS": 10497, "wrapT": 10497}]
        blob = bytes(self.bin) + b"\0" * ((-len(self.bin)) % 4)
        doc["buffers"][0]["byteLength"] = len(blob)
        js = json.dumps(doc, separators=(",", ":")).encode("utf-8")
        js += b" " * ((-len(js)) % 4)
        total = 12 + 8 + len(js) + 8 + len(blob)
        return (struct.pack("<III", 0x46546C67, 2, total)
                + struct.pack("<II", len(js), 0x4E4F534A) + js
                + struct.pack("<II", len(blob), 0x004E4942) + blob)


def build_lod(name: str, shape, level, textures: dict, use_textures: bool):
    groups = lod_groups(shape, level)
    gb = GlbBuilder()
    tris = 0
    lo = np.array([1e9] * 3)
    hi = np.array([-1e9] * 3)
    for ps_index in sorted(groups):
        g = groups[ps_index]
        if not g["idx"]:
            continue
        ps = shape.prim_states[ps_index]
        pos = np.asarray(g["pos"], dtype=np.float32)
        nrm = np.asarray(g["nrm"], dtype=np.float32)
        uv = np.asarray(g["uv"], dtype=np.float32)
        idx = np.asarray(g["idx"], dtype=np.uint32)
        tris += len(idx) // 3
        lo = np.minimum(lo, pos.min(0))
        hi = np.maximum(hi, pos.max(0))

        a_pos = gb.accessor(gb.view(pos.tobytes(), 34962), 5126, len(pos), "VEC3",
                            [pos.min(0).tolist(), pos.max(0).tolist()])
        a_nrm = gb.accessor(gb.view(nrm.tobytes(), 34962), 5126, len(nrm), "VEC3")
        attrs = {"POSITION": a_pos, "NORMAL": a_nrm}
        if len(uv):
            attrs["TEXCOORD_0"] = gb.accessor(gb.view(uv.tobytes(), 34962), 5126, len(uv), "VEC2")
        a_idx = gb.accessor(gb.view(idx.tobytes(), 34963), 5125, len(idx), "SCALAR")

        mat_name = f"{ps.name or 'Mat'}_{ps_index}"
        mat = {"name": mat_name, "doubleSided": True,
               "pbrMetallicRoughness": {"metallicFactor": 0.0, "roughnessFactor": 0.62}}
        mat["alphaMode"] = ("BLEND" if any(h in (ps.name or "").lower() for h in ALPHA_HINTS)
                            else "OPAQUE")
        tex_name = texture_for(shape, ps)
        if use_textures and tex_name:
            entry = textures.get(tex_name.lower())
            if entry is not None:
                mat["pbrMetallicRoughness"]["baseColorTexture"] = {"index": gb.texture(tex_name, entry)}
        gb.materials.append(mat)
        gb.meshes.append({"name": mat_name, "primitives": [{
            "attributes": attrs, "indices": a_idx,
            "material": len(gb.materials) - 1, "mode": 4}]})
        gb.nodes.append({"name": mat_name, "mesh": len(gb.meshes) - 1})

    glb = gb.finish(name)
    stats = {"triangles": tris, "groups": len(gb.meshes),
             "min": None if not gb.meshes else [round(float(x), 3) for x in lo],
             "max": None if not gb.meshes else [round(float(x), 3) for x in hi],
             "bytes": len(glb)}
    return glb, stats


# --------------------------------------------------------------------- main

def find_file(base: Path, name: str) -> Path | None:
    p = base / name
    if p.exists():
        return p
    low = name.lower()
    for f in base.iterdir():
        if f.name.lower() == low:
            return f
    return None


def convert(shape_path: Path, out_dir: Path, all_lods: bool, use_textures: bool,
            png_dir: Path | None, extra_dirs: list[Path] | None = None) -> list[dict]:
    shape = msts_shape.load(str(shape_path))
    base = shape_path.parent
    textures: dict[str, np.ndarray] = {}
    missing: list[str] = []
    if use_textures:
        for image in shape.images:
            f = find_file(base, image)
            for extra in extra_dirs or []:
                if f is None:
                    f = find_file(extra, image)
            if f is None:
                missing.append(image)
                continue
            try:
                rgba = msts_ace.load_ace(f)
            except Exception as exc:  # noqa: BLE001
                missing.append(f"{image} ({exc})")
                continue
            textures[image.lower()] = rgba
            if png_dir is not None:
                png_dir.mkdir(parents=True, exist_ok=True)
                msts_ace.write_png(png_dir / (Path(image).stem + ".png"), rgba)

    results = []
    seen_lods = 0
    for lc in shape.lod_controls:
        for level in lc.distance_levels:
            if not all_lods and seen_lods > 0:
                continue
            suffix = "" if seen_lods == 0 else f"_LOD{seen_lods}"
            out = out_dir / f"{shape_path.stem}{suffix}.glb"
            glb, stats = build_lod(shape_path.stem, shape, level, textures, use_textures)
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(glb)
            stats.update({"file": str(out), "lod": seen_lods,
                          "distance": level.distance_level_header.dlevel_selection})
            results.append(stats)
            seen_lods += 1
    return results, missing


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("shapes", nargs="+", type=Path)
    ap.add_argument("-o", "--out", type=Path, required=True)
    ap.add_argument("--first-lod-only", action="store_true")
    ap.add_argument("--no-textures", action="store_true")
    ap.add_argument("--no-png", action="store_true", help="do not write loose PNG files")
    ap.add_argument("--tex-dir", action="append", type=Path, default=[],
                    help="extra folder to look for .ace textures (repeatable)")
    args = ap.parse_args(argv)

    for sp in args.shapes:
        png_dir = None if args.no_png else args.out / "textures"
        results, missing = convert(sp, args.out, not args.first_lod_only,
                                   not args.no_textures, png_dir, args.tex_dir)
        print(f"== {sp.name}")
        for r in results:
            print(f"  LOD{r['lod']} d={r['distance']:.0f} tris={r['triangles']} "
                  f"groups={r['groups']} bbox={r['min']}..{r['max']} "
                  f"{r['bytes'] / 1024:.0f} KiB -> {Path(r['file']).name}")
        if missing:
            print(f"  missing/unreadable textures: {', '.join(missing)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
