"""python -B clean.py INPUT_GLB_DIR EMPTY_OUTPUT_DIR [model ...]
Strip artwork and smooth the supplied Rail Island GLBs. Rebuild the
China Star nose and lamp assemblies separately from the moving rig.
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np
from normals import smooth


# Numbers here are source mesh fingerprints, NOT general rules for other files.
ART = {
    "crh2g": "ink lettering",
    "qj": "plateText",
    "cr400af": "legend lettering orange",
    "crh380a": "lettering mark",
    "crh380am": "lettering mark",
    "crh3a": "lettering white",
    "crh5a": "lettering classRed",
    "df4": "white plate",
    "crh6a": "lettering",
    "c70-wagon": "wgInk wgInkOld",
    "blue-arrow": "emblemGrey lettering logoRed numberRed",
    "china-star": "emblemBlue emblemRed marking numberRed plate",
    "cr200j": "crWhite emblem lettering nameInk",
    "hxd3d": "white mark",
    "hxd2": "cnWhite cnRed cnRedDull",
    "hxd3c": "letter mark emblem",
    "cr450af": "lettering legend gold markYellow",
    "crh3c": "letterBlack lettering displayText",
    "crh380d": "letterBlack letterWhite lettering displayText",
    "df8b": "white maker notice plate",
}
# (original triangle count, removed triangle count, per-face selection).
# Only apply to direct body children. Door bands use the same materials.
SHARED = {
    # QJ: front board artwork and both cab numbers share the handrail paint.
    ("qj", "white"): (780, 286, lambda x, y, z:
        ((x > 7.57) & (abs(z) < .99)) |
        ((x < -6.4) & (x > -7.6) & (y > 2.17) & (y < 2.43) & (abs(z) > 1.56))),
    ("cr400af", "white"): (482, 32, lambda x, y, z: (x < -10) & (y > 2)),
    ("crh380am", "blue"): (432, 68, lambda x, y, z: y > 2),
    ("crh5a", "blue"): (388, 152, lambda x, y, z: y > 2),
    ("crh6a", "white"): (3388, 116, lambda x, y, z:
        (x > 6.3) & (x < 7.71) & (y > 2.1) & (y < 2.7) & (abs(z) > 1.5)),
    ("crh6a", "insulatorRed"): (228, 4, lambda x, y, z: y < 2),
    ("blue-arrow", "navy"): (1616, 1166, lambda x, y, z: y > 1.72),
    ("cr450af", "white"): (280, 132, lambda x, y, z: y > 1.9),
    ("crh3c", "blue"): (544, 116, lambda x, y, z: (x < 0) & (y > 1.85)),
    ("crh3c", "cabMask"): (198, 68, lambda x, y, z: x > 11.7),
    ("crh380d", "blue"): (722, 152, lambda x, y, z: (x < 0) & (y > 1.85)),
}


def read(path):
    buf = path.read_bytes()
    magic, version, length, size, tag = struct.unpack_from("<4sIII4s", buf)
    assert (magic, version, length, tag) == (b"glTF", 2, len(buf), b"JSON")
    doc = json.loads(buf[20:20+size])
    length, tag = struct.unpack_from("<I4s", buf, 20+size)
    assert tag == b"BIN\0" and length == len(buf)-28-size
    data = buf[28+size:]
    blocks = []
    images = {im["bufferView"] for im in doc.get("images", [])}
    assert len(doc["accessors"]) + len(images) == len(doc["bufferViews"])
    for i, v in enumerate(doc["bufferViews"]):
        if i not in images:
            a = doc["accessors"][i]
            assert a["bufferView"] == i and not a.get("byteOffset", 0)
        start = v.get("byteOffset", 0)
        blocks.append(data[start:start+v["byteLength"]])
    return doc, blocks


def write(path, d, blocks):
    data = bytearray()
    for v, block in zip(d["bufferViews"], blocks, strict=True):
        v.update(byteOffset=len(data), byteLength=len(block))
        data.extend(block)
        data.extend(bytes(-len(data) % 4))
    d["buffers"][0]["byteLength"] = len(data)
    meta = json.dumps(d, separators=(",", ":")).encode()
    meta += b" " * (-len(meta) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28+len(meta)+len(data), len(meta), b"JSON")
    with path.open("xb") as out:
        out.write(header + meta + struct.pack("<I4s", len(data), b"BIN\0") + data)


def compact(values, removed):
    kept = [i for i in range(len(values)) if i not in removed]
    return [values[i] for i in kept], {old: new for new, old in enumerate(kept)}


def clean(source, dest, key):
    d, blocks = read(source)
    top = d["nodes"][d["scenes"][0]["nodes"][0]]
    assert top["name"] == "proc-vehicle-cr-" + key
    remove = set(ART[key].split())
    shared = {name for model, name in SHARED if model == key}
    nodes, meshes, accessors, materials = set(), set(), set(), set()
    counts = {}
    sections = top.get("extras", {}).get("rig", {}).get("sections", [])
    parents = {s["node"] for s in sections}
    shells = [n for n in d["nodes"] if n["name"] in parents] if parents else [top]
    if key == "qj":
        shells = [next(n for n in d["nodes"] if n["name"] == "body")]
    for ni in [i for shell in shells for i in shell["children"]]:
        node = d["nodes"][ni]
        if "mesh" not in node:
            continue
        name = node["name"]
        if name not in remove | shared:
            continue
        mi = node["mesh"]
        p, = d["meshes"][mi]["primitives"]
        assert "indices" not in p and p["mode"] == 4
        assert name == d["materials"][p["material"]]["name"]
        attrs = p["attributes"]
        assert set(attrs) == {"POSITION", "NORMAL"}
        faces = np.frombuffer(blocks[attrs["POSITION"]], "<f4").reshape(-1, 3, 3)
        if name in remove:
            assert not node.get("children")
            nodes.add(ni)
            meshes.add(mi)
            accessors.update(attrs.values())
            materials.add(p["material"])
            counts[name] = counts.get(name,0) + len(faces)
        else:
            expected, count, test = SHARED[key, name]
            mask = test(*faces.mean(axis=1).T)
            assert len(faces) == expected and mask.sum() == count, (key, name, mask.sum())
            counts[name] = count
            for ai in attrs.values():
                a = d["accessors"][ai]
                assert a["count"] == 3*expected and a["componentType"] == 5126
                vec = np.frombuffer(blocks[ai], "<f4").reshape(-1, 3, 3)[~mask].reshape(-1, 3)
                a.update(count=len(vec), min=vec.min(0).tolist(), max=vec.max(0).tolist())
                blocks[ai] = vec.tobytes()
    assert set(counts) == remove | shared
    d["nodes"], nm = compact(d["nodes"], nodes)
    d["meshes"], mm = compact(d["meshes"], meshes)
    d["materials"], mt = compact(d["materials"], materials)
    d["accessors"], am = compact(d["accessors"], accessors)
    d["bufferViews"], _ = compact(d["bufferViews"], accessors)
    blocks, _ = compact(blocks, accessors)
    for scene in d["scenes"]:
        scene["nodes"] = [nm[i] for i in scene["nodes"]]
    for n in d["nodes"]:
        if "mesh" in n:
            n["mesh"] = mm[n["mesh"]]
        if "children" in n:
            n["children"] = [nm[i] for i in n["children"] if i not in nodes]
    for a in d["accessors"]:
        a["bufferView"] = am[a["bufferView"]]
    for mesh in d["meshes"]:
        for p in mesh["primitives"]:
            p["material"] = mt[p["material"]]
            p["attributes"] = {k: am[v] for k, v in p["attributes"].items()}
    for anim in d.get("animations", []):
        for channel in anim["channels"]:
            target = channel["target"]
            target["node"] = nm[target["node"]]
        for sampler in anim["samplers"]:
            for k in ("input", "output"):
                sampler[k] = am[sampler[k]]
    smooth(d, blocks, key)
    if key == "china-star":
        from china_star import rebuild
        from star_cab import fit_cab
        rebuild(d, blocks)
        fit_cab(d, blocks)
    if key == "qj":
        from qj_detail import rebuild as rebuild_qj
        rebuild_qj(d, blocks)
        # Rename before importing so the paths within running stay valid.
        # The running clip drives the linkage; the vehicle controller rolls the axles.
        for n in d["nodes"]:
            if n["name"] in ("bogie0", "bogie2"):
                n["name"] = "bogey_A" if n["name"] == "bogie0" else "bogey_B"
            elif n["name"].startswith("wheelset-"):
                axle = n["name"].split("-")[1]
                n["name"] = "wheel_"+axle
    write(dest, d, blocks)
    assert read(dest) == (d, blocks)
    print(key, sum(counts.values()), counts)


if __name__ == "__main__":
    src, dst = map(Path, sys.argv[1:3])
    dst.mkdir(exist_ok=True)
    for model in sys.argv[3:] or ART:
        file = "proc-vehicle-cr-" + model + ".glb"
        clean(src / file, dst / file, model)
