"""Fit the exported MPFB meshes in glTF coordinates (+Y up, +Z forward).
Run with Python 3, numpy and Pillow after exporting the pedestrian catalog.
"""
import io
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2] / "assets/models/pedestrians"
# Relative face width, jaw width and nose projection (metres).
PORTRAITS = {
    "elder_f_granny": (1.04, 1.05, -.002),
    "elder_m_veteran": (.99, .95, .003),
    "migrant_f_braid": (1.02, .94, .001),
    "migrant_m_blue": (1.05, 1.07, .002),
    "migrant_m_duo": (.96, .97, .004),
    "migrant_m_pole": (1.01, .94, .001),
    "migrant_m_red": (.97, .95, -.001),
    "migrant_m_worker_jacket": (.97, 1.04, .003),
    "migrant_m_worker_overall": (1.03, .95, -.002),
    "traveler_f_maroon": (.96, .93, .002),
    "traveler_f_white": (1.04, 1.01, -.002),
    "traveler_m_office": (.96, 1.03, .003),
    "traveler_m_student": (1.02, .96, -.001),
}


def middle(points):
    return (points.min(0) + points.max(0)) / 2


def tailor(name, image):
    # female_casualsuit01: front/back panels run horizontally, collar at right.
    im = image.convert("RGB").resize((512, 512))
    pixels = np.array(im, dtype=float)
    y, x = np.indices((512, 512))
    shirt = (y < 218) | ((x > 370) & (y > 285) & (y < 470))
    logo = (x - 404)**2 + (y - 119)**2 < 41**2
    pixels[logo] = pixels[y[logo], x[logo] - 70]
    tint = {"elder_f_granny": [53, 71, 88], "migrant_f_braid": [68, 91, 111],
            "traveler_f_maroon": [137, 65, 66], "traveler_f_white": [204, 198, 178]}[name]
    value = pixels.mean(2)
    shade = np.clip(value / np.median(value[85:145, 305:359]), .42, 1.35)
    pixels[shirt] = shade[shirt, None] * tint
    if name == "traveler_f_white":
        pixels[shirt & (x % 23 < 4)] *= [.45, .55, .63]
    if name in ("elder_f_granny", "migrant_f_braid"):
        pixels[~shirt] = (value[~shirt, None] * .45 + 17) * [.84, .92, 1.]
    im = Image.fromarray(np.clip(pixels, 0, 255).astype("uint8"))
    pen = ImageDraw.Draw(im)
    if name == "elder_f_granny":
        for u in range(16, 500, 19):
            for v in range(18, 210, 18):
                pen.ellipse((u, v, u+2, v+2), fill=(127, 145, 151))
        pen.rectangle((265, 114, 483, 121), fill=(40, 55, 74))
        for u in range(284, 477, 29):
            pen.ellipse((u, 115, u+4, 119), fill=(171, 175, 168))
    return im


def fit(entry, raw):
    name = entry["id"]
    length = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20:20+length])
    if doc["asset"].get("extras", {}).get("pedestrian_fit"):
        return raw
    data = raw[28+length:]
    chunks = []
    for view in doc["bufferViews"]:
        start = view.get("byteOffset", 0)
        chunks.append(bytearray(data[start:start+view["byteLength"]]))
    prim = doc["meshes"][0]["primitives"]
    joints = [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]]

    def attribute(i, key):
        a = doc["accessors"][prim[i]["attributes"][key]]
        dtype = {5126: "<f4", 5121: "u1", 5123: "<u2"}[a["componentType"]]
        return np.frombuffer(chunks[a["bufferView"]], dtype, offset=a.get("byteOffset", 0)).reshape(a["count"], -1)

    pos = [attribute(i, "POSITION") for i in range(len(prim))]
    skin, eyes, brow, hair, suit, shoes = pos[:6]
    mats = [doc["materials"][p["material"]] for p in prim]
    if [m["name"] for m in mats[:3]] != ["Human.body", "Human.low-poly", "Human.eyebrow001"]:
        raise ValueError("Unexpected MPFB material order: " + name)
    for i, mat in enumerate(mats[:6]):
        mat["alphaMode"] = "MASK" if i in (2, 3) else "OPAQUE"
        if i in (2, 3):
            mat["alphaCutoff"] = .26 if i == 2 else .36
        tex = mat["pbrMetallicRoughness"]["baseColorTexture"]["index"]
        img = doc["images"][doc["textures"][tex]["source"]]
        slot = img["bufferView"]
        image = Image.open(io.BytesIO(chunks[slot]))
        if i == 1:
            # Dark brown irises, subdued sclera at street viewing distance.
            rgb = np.array(image.convert("RGB"), dtype=float)
            iris = rgb[:, :, 0] - rgb[:, :, 2] > 28
            rgb[iris] *= [.43, .39, .37]
            image = Image.fromarray(np.uint8(rgb * .90))
        elif i == 2:
            # Thin strands alias badly under alpha test. Filter the silhouette,
            # not the skin; keep a soft brown rather than black cutout.
            alpha = image.getchannel("A").filter(ImageFilter.GaussianBlur(1.35))
            color = (91, 78, 67) if name.startswith("elder_") else (63, 44, 34)
            image = Image.new("RGB", image.size, color)
            image.putalpha(alpha)
        elif i == 4 and "female_casualsuit01" in mat["name"]:
            image = tailor(name, image)
        elif i == 3 and name == "elder_f_granny":
            rgb = np.array(image.convert("RGBA"))
            rgb[:, :, :3] = rgb[:, :, :3].astype(float) * .85 + 43
            image = Image.fromarray(rgb)
        else:
            continue
        stream = io.BytesIO()
        image.save(stream, "PNG")
        img["mimeType"] = "image/png"
        chunks[slot] = stream.getvalue()

    ey, ez = eyes.mean(0)[1:]
    width, jaw, nose = PORTRAITS[name]
    for mesh in pos[:4]:
        x, y, z = mesh.T
        lower = np.clip((ey - y) / .085, 0, 1)
        blend = np.clip((y - ey + .165) / .07, 0, 1)
        x *= 1 + (width - 1 + (jaw - 1)*lower)*blend
    x, y, z = skin.T
    z += nose*np.exp(-(x/.016)**2 - ((y-ey+.027)/.025)**2)*np.clip((z-ez+.01)/.02, 0, 1)
    # Pull fringe up over the brow without moving the back or sideburns.
    x, y, z = hair.T
    front = np.clip((z-ez+.036)/.04, 0, 1) * np.clip((.089-abs(x))/.029, 0, 1)
    y += front * np.maximum(0, ey + .041 + .12*x - y) * .91
    z -= front * np.maximum(0, z-ez-.008)*.6
    if "female_casualsuit01" in mats[4]["name"]:
        x, y, z = suit.T
        loose = {"elder_f_granny": .16, "migrant_f_braid": .105,
                 "traveler_f_maroon": .045, "traveler_f_white": .08}[name]
        waist = np.exp(-((y/ey-.67)/.13)**2)
        x *= 1 + loose * waist * np.clip((.205-abs(x))/.055, 0, 1)
        z += loose * waist * (z-.03)
        x += loose * .08 * np.tanh((x-np.sign(x)*.11)/.04) * np.clip((.77-y)/.28, 0, 1)

    def on_bone(i, bone):
        return attribute(i, "JOINTS_0")[:, 0] == joints.index(bone)

    for i, v in enumerate(pos[6:], 6):
        ids = on_bone(i, "head")
        if ids.any():
            hat = v[ids]
            helmet = "helmet" in mats[i]["name"]
            hat -= middle(hat)
            if helmet:
                # Seat the lower shell in the brim instead of exposing a ball.
                hat[:, 1] = np.maximum(hat[:, 1], -.079)
            hat *= [.72, .67, .79] if helmet else [.83, .79, .80]
            hat += [0, ey + (.076 if helmet else .072), ez - (.059 if helmet else .036)]
            v[ids] = hat
        ids = on_bone(i, "spine_03")
        if ids.any():
            pack = v[ids]
            if "shoulder_pole" in entry["luggage"]:
                if "rope" in mats[i]["name"]:
                    pack[:, 1] = (pack[:, 1]-1.069)*1.13+1.068
                    pack[:, 2] -= .035
                pack[:, 1] += suit[:, 1].max() - 1.325
                pack[:, 2] += .026
            elif "woven" in entry["luggage"]:
                pack[:] = (pack-[.02, 1.10, -.29])*[.68, .73, .65] + [0, ey-.33, -.185]
            else:
                pack[:] = (pack-[0, 1.16, -.20])*[.88, .88, .9] + [0, suit[:, 1].max()-.243, -.154]
            v[ids] = pack

    side = entry["carry"]
    if side in ("l", "r"):
        bone = "hand_" + side
        palm = middle(skin[on_bone(0, bone)])
        sign = 1 if side == "l" else -1
        palm += [sign*.009, -.019, .018]
        for i, v in enumerate(pos[6:], 6):
            ids = on_bone(i, bone)
            if not ids.any():
                continue
            part = v[ids]
            if "suitcase" in entry["luggage"]:
                x, y, z = part.T
                if "suitcase" in mats[i]["name"]:
                    ribs = z > .31
                    z[ribs] -= .124
                    y[:] = .255 + (y-.255)*(.44/.24)
                    z[:] = .10 + (z-.10)*(.24/.44)
                else:
                    rods = y > .20
                    y[rods] = .46 + (y[rods]-.46)*(palm[1]-.46)/(y.max()-.022-.46)
                # Rotate the case so the narrow side faces forwards.
                part = np.column_stack((palm[0]+.07-z, y, palm[2]+x+.148))
            else:
                woven = "duffel" not in entry["luggage"]
                cx = sign*(.233 if woven else .223)
                center_z = .182 if woven else .172
                top = entry[bone][2] + (.109 if woven else .077)
                x, y, z = part.T
                drop = top-y
                taper = np.clip(drop/.165, .15, 1)
                part = np.column_stack((palm[0] + sign*.045*taper + (center_z-z)*.62*taper,
                                        palm[1]-.76*drop, palm[2]+(x-cx)*.76))
            v[ids] = part
            normal = attribute(i, "NORMAL")
            nx, ny, nz = normal[ids].T
            rotated = np.column_stack((-nz, ny, nx))
            if "suitcase" in mats[i]["name"] and "suitcase" in entry["luggage"]:
                rotated *= [.44/.24, .24/.44, 1]
            normal[ids] = rotated / np.maximum(np.linalg.norm(rotated, axis=1, keepdims=True), 1e-8)
    for i, points in enumerate(pos):
        a = doc["accessors"][prim[i]["attributes"]["POSITION"]]
        a.update(min=points.min(0).tolist(), max=points.max(0).tolist())
    doc["asset"].setdefault("extras", {})["pedestrian_fit"] = 1
    binary = bytearray()
    for view, chunk in zip(doc["bufferViews"], chunks):
        view.update(byteOffset=len(binary), byteLength=len(chunk))
        binary.extend(chunk)
        binary.extend(bytes(-len(binary) % 4))
    doc["buffers"][0]["byteLength"] = len(binary)
    meta = json.dumps(doc, separators=(",", ":")).encode()
    meta += b" " * (-len(meta) % 4)
    result = (struct.pack("<4sIII4s", b"glTF", 2, 28+len(meta)+len(binary), len(meta), b"JSON")
              + meta + struct.pack("<I4s", len(binary), b"BIN\0") + binary)
    entry.update(height_m=round(float(max(v[:, 1].max() for v in pos)), 3), file_kb=len(result)//1024)
    return result


def main():
    catalog = json.loads((ROOT/"manifest.json").read_text(encoding="utf8"))
    updates = {}
    for entry in catalog["variants"]:
        path = ROOT / entry["file"]
        raw = path.read_bytes()
        fitted = fit(entry, raw)
        if raw != fitted:
            updates[path] = fitted
    for path, data in updates.items():
        path.write_bytes(data)
    if updates:
        for path in ("manifest.json", "catalog.json"):
            (ROOT/path).write_text(json.dumps(catalog, ensure_ascii=False, indent=2), encoding="utf8", newline="\n")
    print("Fitted", len(updates), "pedestrians")


if __name__ == "__main__":
    main()
