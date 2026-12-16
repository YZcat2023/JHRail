"""把 SS1 GLB 规整成车辆插件约定的节点树（可重复运行，原始文件备份在 .godot/ss1_r24_source.glb）。

约定（三方作者规范）：
  - 灯具节点：light_l_*（主灯）/ light_m_*（下部灯）/ light_s_*（小灯，SS1 无）；
    节点原点 = 灯口发光面中心，节点 -Z = 出光方向。
  - 轮对：wheel_01..06（父节点），原点 = 车轴中心，绕本地 Z 轴滚动；子节点为原车轮零件。
  - 转向架：bogey_A / bogey_B，原点 = 转向架中心（心盘位置）；子节点含构架零件与轮对。
  - 雨刷：wiper_A1/A2/B1/B2，原点 = 雨刮驱动轴中心。
  - 受电弓：pantograph_A / pantograph_B，原点 = 升弓转轴中心。
"""
import json
import math
import shutil
import struct
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "assets/models/ss1/ss1_r24.glb"
BAK = ROOT / ".godot/ss1_r24_source.glb"

DT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def load_glb(path):
    raw = path.read_bytes()
    magic, ver, total = struct.unpack("<4sII", raw[:12])
    assert magic == b"glTF" and ver == 2
    off = 12
    chunks = []
    while off < total:
        clen, ctype = struct.unpack("<I4s", raw[off:off + 8])
        off += 8
        chunks.append((ctype, raw[off:off + clen]))
        off += clen
    return json.loads(chunks[0][1].decode("utf-8")), bytearray(chunks[1][1])


def save_glb(path, j, binbuf):
    while len(binbuf) % 4:
        binbuf.append(0)
    j["buffers"][0]["byteLength"] = len(binbuf)
    js = json.dumps(j, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    js += b" " * ((4 - len(js) % 4) % 4)
    total = 12 + 8 + len(js) + 8 + len(binbuf)
    out = struct.pack("<4sII", b"glTF", 2, total)
    out += struct.pack("<I4s", len(js), b"JSON") + js
    out += struct.pack("<I4s", len(binbuf), b"BIN\x00") + bytes(binbuf)
    path.write_bytes(out)


class GLB:
    def __init__(self, j, binbuf):
        self.j = j
        self.bin = binbuf

    def read_acc(self, k):
        a = self.j["accessors"][k]
        bv = self.j["bufferViews"][a["bufferView"]]
        assert bv.get("byteStride", 0) in (0, None)
        nc = NC[a["type"]]
        cs = np.dtype(DT[a["componentType"]]).itemsize
        st = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        arr = np.frombuffer(bytes(self.bin[st:st + a["count"] * nc * cs]), dtype=DT[a["componentType"]])
        return arr.reshape(a["count"], nc) if nc > 1 else arr

    def add_acc(self, arr, ctype, atype, target=None, minmax=False):
        while len(self.bin) % 4:
            self.bin.append(0)
        data = np.ascontiguousarray(arr, dtype=DT[ctype]).tobytes()
        bv = {"buffer": 0, "byteOffset": len(self.bin), "byteLength": len(data)}
        if target:
            bv["target"] = target
        self.bin += data
        self.j["bufferViews"].append(bv)
        acc = {"bufferView": len(self.j["bufferViews"]) - 1, "componentType": ctype,
               "count": int(arr.shape[0]), "type": atype}
        if minmax:
            a = np.asarray(arr, dtype=np.float32)
            acc["min"] = [float(x) for x in a.min(0)]
            acc["max"] = [float(x) for x in a.max(0)]
        self.j["accessors"].append(acc)
        return len(self.j["accessors"]) - 1

    def prim_arrays(self, pr):
        attrs = {k: self.read_acc(v) for k, v in pr["attributes"].items()}
        idx = self.read_acc(pr["indices"]).reshape(-1, 3).astype(np.int64)
        return attrs, idx

    def build_prim(self, attrs, tri_idx, material, offset=None, bake_rot=None):
        used, inv = np.unique(tri_idx.reshape(-1), return_inverse=True)
        new_attrs = {}
        for k, a in attrs.items():
            sub = a[used]
            if k == "POSITION":
                p = sub.astype(np.float64)
                if offset is not None:
                    p = p - np.asarray(offset, dtype=np.float64)
                if bake_rot is not None:
                    # 节点带旋转时，把逆旋转烘进顶点，保持模型空间里的可见几何不被转动。
                    p = p @ bake_rot
                p = p.astype(np.float32)
                new_attrs[k] = self.add_acc(p, 5126, "VEC3", 34962, minmax=True)
            elif k == "NORMAL":
                n = sub.astype(np.float64)
                if bake_rot is not None:
                    n = n @ bake_rot
                new_attrs[k] = self.add_acc(n.astype(np.float32), 5126, "VEC3", 34962)
            elif k == "TEXCOORD_0":
                new_attrs[k] = self.add_acc(sub.astype(np.float32), 5126, "VEC2", 34962)
            else:
                raise RuntimeError("unhandled attribute " + k)
        idx_acc = self.add_acc(inv.reshape(-1).astype(np.uint32), 5125, "SCALAR", 34963)
        return {"attributes": new_attrs, "indices": idx_acc, "material": material}

    def split_prim(self, pr, label_fn):
        attrs, idx = self.prim_arrays(pr)
        pos = attrs["POSITION"].astype(np.float64)
        labels = label_fn(pos[idx].mean(1))
        out = {}
        for lb in np.unique(labels):
            out[int(lb)] = (attrs, idx[labels == lb], pr.get("material"))
        return out

    def node_aabb(self, i):
        m = self.j["meshes"][self.j["nodes"][i]["mesh"]]
        mn = np.full(3, 1e18)
        mx = np.full(3, -1e18)
        for pr in m["primitives"]:
            a = self.j["accessors"][pr["attributes"]["POSITION"]]
            mn = np.minimum(mn, a["min"])
            mx = np.maximum(mx, a["max"])
        return mn, mx

    def shift_node_mesh(self, i, offset):
        src = self.j["meshes"][self.j["nodes"][i]["mesh"]]
        prims = []
        for pr in src["primitives"]:
            attrs, tidx = self.prim_arrays(pr)
            prims.append(self.build_prim(attrs, tidx, pr.get("material"), offset=offset))
        self.j["meshes"].append({"name": str(src.get("name", self.j["nodes"][i].get("name", ""))) + " | pivot",
                                 "primitives": prims})
        self.j["nodes"][i]["mesh"] = len(self.j["meshes"]) - 1

    def add_node(self, name, prims=None, translation=None, rotation=None):
        node = {"name": name}
        if prims is not None:
            self.j["meshes"].append({"name": name, "primitives": prims})
            node["mesh"] = len(self.j["meshes"]) - 1
        if translation is not None:
            node["translation"] = [float(x) for x in translation]
        if rotation is not None:
            node["rotation"] = [float(x) for x in rotation]
        self.j["nodes"].append(node)
        return len(self.j["nodes"]) - 1


def quat_matrix(q):
    x, y, z, w = [float(v) for v in q]
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ], dtype=np.float64)


def disc_arrays(radius=0.46, seg=24):
    vs = [(0.0, 0.0, 0.0)]
    for k in range(seg):
        t = 2.0 * math.pi * k / seg
        vs.append((radius * math.cos(t), radius * math.sin(t), 0.0))
    ns = [(0.0, 0.0, -1.0)] * (seg + 1)
    tris = [(0, 1 + (k + 1) % seg, 1 + k) for k in range(seg)]
    return (np.array(vs, dtype=np.float32), np.array(ns, dtype=np.float32),
            np.array(tris, dtype=np.uint32))


def main():
    BAK.parent.mkdir(parents=True, exist_ok=True)
    if not BAK.exists():
        shutil.copy2(SRC, BAK)
    j, binbuf = load_glb(BAK)
    g = GLB(j, binbuf)
    nodes = j["nodes"]
    roots = list(j["scenes"][0]["nodes"])
    removed = set()
    new_roots = []

    def nm(i):
        return str(nodes[i].get("name", ""))

    # ---------------- 轮对 wheel_01..06 ----------------
    wheel_kw = ("车轮", "车轴", "轮心铸造轮辋", "轮毂", "轮辐")
    wheel_nodes = [i for i in range(len(nodes)) if any(k in nm(i) for k in wheel_kw)]
    centers = {}
    for i in wheel_nodes:
        if nm(i).startswith("车轮"):
            mn, mx = g.node_aabb(i)
            cx = round(float((mn[0] + mx[0]) * 0.5), 1)
            cy = round(float((mn[1] + mx[1]) * 0.5), 1)
            centers[cx] = cy
    center_xs = sorted(centers.keys())
    assert len(center_xs) == 6, center_xs
    print("wheel centers:", [(cx, centers[cx]) for cx in center_xs])
    wheel_members = {cx: [] for cx in center_xs}
    for i in wheel_nodes:
        mn, mx = g.node_aabb(i)
        cx = float((mn[0] + mx[0]) * 0.5)
        nearest = min(center_xs, key=lambda c: abs(c - cx))
        wheel_members[nearest].append(i)
    wheel_ids = {}
    for wi, cx in enumerate(center_xs):
        pivot = np.array([cx, centers[cx], 0.0])
        members = wheel_members[cx]
        children = []
        for i in members:
            g.shift_node_mesh(i, pivot)
            removed.add(i)
            children.append(i)
        nid = g.add_node("wheel_%02d" % (wi + 1), translation=pivot)
        nodes[nid]["children"] = children
        wheel_ids[cx] = (nid, pivot)
        print("  wheel_%02d pivot=%s parts=%d" % (wi + 1, pivot.round(2), len(children)))

    # ---------------- 转向架 bogey_A / bogey_B ----------------
    bogie_set = [i for i in range(161, 445) if i not in wheel_nodes]
    bogie_groups = {}
    for sign, suffix in ((1, "A"), (-1, "B")):
        bogie_groups[suffix] = [i for i in bogie_set if float((g.node_aabb(i)[0][0] + g.node_aabb(i)[1][0]) * 0.5) * sign > 0]
    for sign, suffix in ((1, "A"), (-1, "B")):
        members = bogie_groups[suffix]
        mn = np.full(3, 1e18)
        mx = np.full(3, -1e18)
        for i in members:
            a, b = g.node_aabb(i)
            mn = np.minimum(mn, a)
            mx = np.maximum(mx, b)
        pivot = np.array([(mn[0] + mx[0]) * 0.5, (mn[1] + mx[1]) * 0.5, 0.0])
        children = []
        for i in members:
            g.shift_node_mesh(i, pivot)
            removed.add(i)
            children.append(i)
        # 轮对作为转向架子节点：轮对本地平移改为相对转向架
        for cx, (wid, wpiv) in wheel_ids.items():
            if cx * sign > 0:
                nodes[wid]["translation"] = [float(x) for x in (wpiv - pivot)]
                children.append(wid)
        nid = g.add_node("bogey_" + suffix, translation=pivot)
        nodes[nid]["children"] = children
        new_roots.append(nid)
        print("bogey_%s pivot=%s parts=%d wheels=%d" % (suffix, pivot.round(2), len(members), len(children) - len(members)))

    # ---------------- 雨刷 wiper_A1/A2/B1/B2 ----------------
    wiper_src = [70, 71, 72]
    attrs0, _ = g.prim_arrays(j["meshes"][nodes[70]["mesh"]]["primitives"][0])
    pos0 = attrs0["POSITION"].astype(np.float64)
    quad = {}
    for i in wiper_src:
        for pr in j["meshes"][nodes[i]["mesh"]]["primitives"]:
            for code, val in g.split_prim(pr, lambda c: np.where(c[:, 0] > 0, 0, 1) * 2 + np.where(c[:, 2] > 0, 0, 1)).items():
                quad.setdefault(code, []).append(val)
    for code in sorted(quad):
        sx = 1 if code < 2 else -1
        sz = 1 if code % 2 == 0 else -1
        q = pos0[(pos0[:, 0] * sx > 0) & (pos0[:, 2] * sz > 0)]
        pivot = (q.min(0) + q.max(0)) * 0.5
        prims = [g.build_prim(a, t, m, offset=pivot) for (a, t, m) in quad[code]]
        name = "wiper_%s%d" % ("A" if sx > 0 else "B", 1 if sz > 0 else 2)
        nid = g.add_node(name, prims=prims, translation=pivot)
        new_roots.append(nid)
        print("%s pivot=%s" % (name, pivot.round(2)))
    for i in wiper_src:
        removed.add(i)

    # ---------------- 受电弓 pantograph_A / pantograph_B ----------------
    panto_src = [64, 65, 66, 67, 68, 69, 125, 126, 127, 128, 129, 130]
    attrs67, _ = g.prim_arrays(j["meshes"][nodes[67]["mesh"]]["primitives"][0])
    p67 = attrs67["POSITION"].astype(np.float64)
    panto_quad = {}
    for i in panto_src:
        for pr in j["meshes"][nodes[i]["mesh"]]["primitives"]:
            for code, val in g.split_prim(pr, lambda c: np.where(c[:, 0] > 0, 0, 1)).items():
                panto_quad.setdefault(code, []).append(val)
    for code in sorted(panto_quad):
        sx = 1 if code == 0 else -1
        q = p67[p67[:, 0] * sx > 0]
        pivot = (q.min(0) + q.max(0)) * 0.5
        prims = [g.build_prim(a, t, m, offset=pivot) for (a, t, m) in panto_quad[code]]
        name = "pantograph_" + ("A" if sx > 0 else "B")
        nid = g.add_node(name, prims=prims, translation=pivot)
        new_roots.append(nid)
        print("%s pivot=%s prims=%d" % (name, pivot.round(2), len(prims)))
    for i in panto_src:
        removed.add(i)

    # ---------------- 灯：主灯 light_l_* ----------------
    src101 = j["meshes"][nodes[101]["mesh"]]["primitives"][0]
    attrs, idx = g.prim_arrays(src101)
    pos = attrs["POSITION"].astype(np.float64)
    cen = pos[idx].mean(1)
    for sx, suffix in ((1, "A"), (-1, "B")):
        sel = idx[cen[:, 0] * sx > 0]
        p = pos[np.unique(sel)]
        pivot = np.array([p[:, 0].max() if sx > 0 else p[:, 0].min(),
                          (p[:, 1].min() + p[:, 1].max()) * 0.5,
                          (p[:, 2].min() + p[:, 2].max()) * 0.5])
        rot = [0.0, -0.70710678 if sx > 0 else 0.70710678, 0.0, 0.70710678]
        # 主灯直筒是原模型灯壳网格：节点按约定转成 -Z 出光，同时把逆旋转烘进顶点，
        # 避免灯壳本身被跟着转 90°（以前会把灯筒转歪）。
        newpr = g.build_prim(attrs, sel, src101.get("material"), offset=pivot, bake_rot=quat_matrix(rot))
        nid = g.add_node("light_l_主灯直筒_" + suffix, prims=[newpr], translation=pivot, rotation=rot)
        new_roots.append(nid)
        print("light_l_主灯直筒_%s pivot=%s" % (suffix, pivot.round(2)))
    removed.add(101)

    # ---------------- 灯：下部灯 light_m_*（新建发光圆片，装在原灯圈内） ----------------
    j.setdefault("extensionsUsed", [])
    if "KHR_materials_emissive_strength" not in j["extensionsUsed"]:
        j["extensionsUsed"].append("KHR_materials_emissive_strength")
    j["materials"].append({
        "name": "SS1 灯罩 | 暖白发光",
        "pbrMetallicRoughness": {"baseColorFactor": [1.0, 0.93, 0.78, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.25},
        "emissiveFactor": [0.95, 0.86, 0.66],
        "extensions": {"KHR_materials_emissive_strength": {"emissiveStrength": 2.0}},
    })
    lens_mat = len(j["materials"]) - 1
    low = []
    for i in (103, 104):
        attrs, idx = g.prim_arrays(j["meshes"][nodes[i]["mesh"]]["primitives"][0])
        pos = attrs["POSITION"].astype(np.float64)
        cen = pos[idx].mean(1)
        for sx in (1, -1):
            for sz in (1, -1):
                sel = idx[(cen[:, 0] * sx > 0) & (cen[:, 2] * sz > 0)]
                p = pos[np.unique(sel)]
                face = p[:, 0].max() if sx > 0 else p[:, 0].min()
                low.append((sx, sz, float(face), float((p[:, 1].min() + p[:, 1].max()) * 0.5),
                            float((p[:, 2].min() + p[:, 2].max()) * 0.5)))
    for sx in (1, -1):
        side = sorted([r for r in low if r[0] == sx], key=lambda r: -r[4])
        dv, dn, dt = disc_arrays()
        for k, (_, sz, face, cy, cz) in enumerate(side):
            pivot = np.array([face - 0.03 * sx, cy, cz])
            prim = {
                "attributes": {
                    "POSITION": g.add_acc(dv, 5126, "VEC3", 34962, minmax=True),
                    "NORMAL": g.add_acc(dn, 5126, "VEC3", 34962),
                },
                "indices": g.add_acc(dt.reshape(-1), 5125, "SCALAR", 34963),
                "material": lens_mat,
            }
            rot = [0.0, -0.70710678 if sx > 0 else 0.70710678, 0.0, 0.70710678]
            nid = g.add_node("light_m_%s%d" % ("A" if sx > 0 else "B", k + 1), prims=[prim], translation=pivot, rotation=rot)
            new_roots.append(nid)
            print("light_m_%s%d pivot=%s" % ("A" if sx > 0 else "B", k + 1, pivot.round(2)))

    # ---------------- 收尾 ----------------
    j["scenes"][0]["nodes"] = [i for i in roots if i not in removed] + new_roots
    save_glb(SRC, j, binbuf)
    print("saved", SRC, SRC.stat().st_size, "bytes; nodes", len(j["nodes"]), "roots", len(j["scenes"][0]["nodes"]))


if __name__ == "__main__":
    main()
