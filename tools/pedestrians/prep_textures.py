#!/usr/bin/env python3
"""Prepare graded, downscaled diffuse textures for the JHRail 2000s East-Asian pedestrian library.

System Python (Pillow + numpy) pass, run before tools/pedestrians/build_pedestrians.py inside Blender.
All output textures are resized for a low-poly crowd asset (512 for characters, 256 for luggage).
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import re
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
LIB_PATH = Path(__file__).resolve().parent / "pedestrian_library.json"


def resolve_diffuse(mhmat: Path) -> Path:
    txt = mhmat.read_text(encoding="utf-8", errors="ignore")
    m = re.search(r"^\s*diffuseTexture\s+(.+)$", txt, re.M)
    if m:
        name = m.group(1).strip().strip('"').strip("'")
        cand = (mhmat.parent / name).resolve()
        if cand.exists():
            return cand
        cand = (mhmat.parent / "textures" / os.path.basename(name)).resolve()
        if cand.exists():
            return cand
    diff = sorted(mhmat.parent.glob("*_diffuse.png"))
    if diff:
        return diff[0]
    pngs = sorted(mhmat.parent.glob("*.png"))
    if pngs:
        return pngs[0]
    raise FileNotFoundError(f"cannot resolve diffuse texture from {mhmat}")


def smooth_noise(seed: int, size: int, cells: int = 14) -> np.ndarray:
    rng = np.random.default_rng(seed)
    small = rng.random((cells, cells)).astype(np.float32)
    im = Image.fromarray(np.clip(small * 255.0, 0, 255).astype(np.uint8), "L")
    im = im.resize((size, size), Image.Resampling.BICUBIC)
    return np.asarray(im, dtype=np.float32) / 255.0


def soft_stains(rgb: np.ndarray, seed: int, count: int, strength: float) -> np.ndarray:
    """Blotchy dirt/grime patches in texture space (cheap, no UV assumptions)."""
    if count <= 0 or strength <= 0.0:
        return rgb
    h, w, _ = rgb.shape
    rng = np.random.default_rng(seed + 997)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    out = rgb.copy()
    for _ in range(count):
        cx = rng.uniform(0, w)
        cy = rng.uniform(0, h)
        rx = rng.uniform(0.035, 0.16) * w
        ry = rng.uniform(0.035, 0.16) * h
        d = ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2
        mask = np.exp(-d * 1.8)
        darken = 1.0 - strength * mask
        dirt = np.array([0.32, 0.25, 0.19], dtype=np.float32) * 0.35
        out = out * darken[..., None] + dirt[None, None, :] * (mask[..., None] * strength * 0.22)
    return out


def grade_character(
    src: Path,
    dst: Path,
    grade: dict,
    kind: str,
    tone: str,
    seed: int,
    size: int,
) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    is_hair = kind in ("hair", "eyebrow")
    im = Image.open(src).convert("RGBA")
    # resize first: keeps the pass fast and bounds GPU memory
    im = im.resize((size, size), Image.Resampling.LANCZOS)
    arr = np.asarray(im, dtype=np.float32) / 255.0
    rgb = arr[..., :3].copy()
    alpha = arr[..., 3].copy()

    if is_hair:
        # recolor the black_brown source texture to black / grey / light grey while preserving strands
        lum = 0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]
        lum = np.clip((lum - lum.mean()) * 0.95 + lum.mean(), 0.0, 1.0)
        factor = {"black": 0.34, "grey": 1.05, "grey_light": 1.85}.get(tone, 0.34)
        val = np.clip(lum * factor * 0.32 + (0.035 if tone == "black" else 0.12), 0.0, 0.92)
        rgb = np.stack([val * (1.0 if tone == "black" else 0.98), val * (0.97 if tone == "black" else 0.98), val * 0.94], -1)
        out_rgba = np.concatenate([np.clip(rgb, 0, 1), alpha[..., None]], axis=-1)
        Image.fromarray((out_rgba * 255.0 + 0.5).astype(np.uint8), "RGBA").save(dst, optimize=True)
        return

    sat = float(grade.get("sat", 1.0))
    val = float(grade.get("value", 1.0))
    hue_shift = float(grade.get("hue_shift", 0.0))
    tint = grade.get("tint", [1.0, 1.0, 1.0])
    mottle = float(grade.get("mottle", 0.0))

    hsv = np.asarray(im.convert("HSV"), dtype=np.float32)
    h = hsv[..., 0].copy()
    s0 = hsv[..., 1] / 255.0
    v0 = hsv[..., 2] / 255.0
    light_replace = grade.get("light_replace")
    if hue_shift:
        h = np.mod(h + hue_shift / 360.0 * 255.0, 255.0)
    s = np.clip(s0 * sat, 0.0, 1.0)
    v = np.clip(v0 * val, 0.0, 1.0)
    hsv2 = np.stack([h, s * 255.0, v * 255.0], axis=-1)
    rgb = np.asarray(Image.fromarray(np.clip(hsv2, 0, 255).astype(np.uint8), "HSV").convert("RGB"), dtype=np.float32) / 255.0
    rgb *= np.array(tint, dtype=np.float32)[None, None, :]

    if light_replace:
        max_sat = float(light_replace.get("max_sat", 0.28))
        min_v = float(light_replace.get("min_value", 0.55))
        color = np.array(light_replace.get("color", [0.68, 0.70, 0.66]), dtype=np.float32)
        mask = (s0 < max_sat) & (v0 > min_v)
        if np.any(mask):
            shade = np.clip(0.72 + 0.36 * v0[mask], 0.55, 1.2)
            rgb[mask] = color[None, :] * shade[:, None]

    if kind == "clothes" and mottle > 0.0:
        rgb = soft_stains(rgb, seed, count=int(round(4 + mottle * 9)), strength=0.42 * mottle)
    if kind == "skin" and mottle > 0.0:
        rgb = soft_stains(rgb, seed, count=3, strength=0.16 * mottle)

    noise = smooth_noise(seed, size)
    if mottle > 0.0:
        rgb *= (1.0 + (noise[..., None] - 0.5) * (0.24 * mottle))
        fine = smooth_noise(seed + 13, size, cells=64)
        rgb *= (1.0 + (fine[..., None] - 0.5) * (0.08 * mottle))
    # gentle contrast lift + clamp
    rgb = (rgb - 0.5) * 1.035 + 0.5
    rgb = np.clip(rgb, 0.0, 1.0)
    Image.fromarray((rgb * 255.0 + 0.5).astype(np.uint8), "RGB").save(dst, quality=86, optimize=True)


def make_material_texture(name: str, spec: dict, dst: Path, size: int = 256) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    base = np.array(spec.get("base", [0.5, 0.5, 0.5]), dtype=np.float32)
    pattern = str(spec.get("pattern", "plain"))
    weave = float(spec.get("weave", 0.2))
    yy, xx = np.mgrid[0:size, 0:size]
    img = np.ones((size, size, 3), dtype=np.float32) * base[None, None, :]

    if pattern == "woven":
        sa = np.array(spec.get("stripe_a", [0.9, 0.9, 0.9]), dtype=np.float32)
        sb = np.array(spec.get("stripe_b", [0.2, 0.3, 0.6]), dtype=np.float32)
        col = np.zeros((size, size, 3), dtype=np.float32) + base[None, None, :]
        band = (xx // 13) % 9
        col[band == 1] = sa[None, None, :]
        col[band == 2] = sb[None, None, :]
        col[band == 5] = sa[None, None, :]
        col[band == 6] = sb[None, None, :]
        img = col
        img *= (0.88 + 0.12 * np.sin(yy * 1.9)).astype(np.float32)[..., None]
        # tape-strip roughness + horizontal seam
        seam = np.exp(-((yy - size * 0.52) / 3.0) ** 2)
        img *= (1.0 - 0.18 * seam)[..., None]
    elif pattern == "canvas":
        noise = smooth_noise(name.__hash__() & 0x7fffffff, size, cells=48)
        img *= (0.84 + 0.30 * noise)[..., None]
        img *= (0.95 + 0.07 * np.sin(xx * 1.4) * np.sin(yy * 1.4))[..., None]
    elif pattern == "suitcase":
        img *= (0.88 + 0.10 * np.sin(xx * 0.85) + 0.05 * np.sin(yy * 2.1))[..., None]
    else:  # plain
        noise = smooth_noise((name.__hash__() & 0x7fffffff), size, cells=12)
        img *= (0.90 + 0.16 * noise)[..., None]
    # grime mottle
    m = smooth_noise((name.__hash__() & 0x7fffffff) + 31, size, cells=10)
    img *= (1.0 + (m[..., None] - 0.5) * max(0.08, weave * 0.9))
    # darken lower part slightly (dirt / handling)
    img *= (1.0 - 0.14 * (yy / max(1, size - 1)))[..., None]
    img = np.clip(img, 0.0, 1.0)
    Image.fromarray((img * 255.0 + 0.5).astype(np.uint8), "RGB").save(dst, quality=86, optimize=True)


def resolve_asset_dir(base: Path, subdir: str, key: str, kind: str) -> Path:
    cand = base / subdir / key
    if cand.exists():
        return cand
    # hair may be under "hair", clothes/shoes under "clothes"
    raise FileNotFoundError(f"missing {kind} asset dir: {cand}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--assets", default=os.environ.get("MPFB_ASSETS", str(Path(tempfile.gettempdir()) / "jhrail_ped_src" / "mh_repo" / "base")))
    ap.add_argument("--out", default=str(ROOT / "build" / "pedestrians" / "tex"))
    ap.add_argument("--size", type=int, default=512)
    args = ap.parse_args()
    assets = Path(args.assets)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    lib = json.loads(LIB_PATH.read_text(encoding="utf-8"))

    manifest = {"source": str(assets), "size": args.size, "variants": {}, "materials": {}, "eyebrows": {}}
    for idx, v in enumerate(lib["variants"]):
        vid = v["id"]
        vdir = out / vid
        vdir.mkdir(parents=True, exist_ok=True)
        entry = {}
        seed = (vid.__hash__() & 0x7fffffff) + idx * 101

        # skin
        skin_dir = assets / "skins" / v["skin"]
        skin_mat = skin_dir / f"{v['skin']}.mhmat"
        skin_src = resolve_diffuse(skin_mat)
        skin_dst = vdir / "skin.jpg"
        grade_character(skin_src, skin_dst, v.get("skin_grade", {}), "skin", "", seed + 1, args.size)
        entry["skin"] = str(skin_dst)

        # clothes
        clothes_dir = assets / "clothes" / v["clothes"]
        clothes_mat = clothes_dir / f"{v['clothes']}.mhmat"
        clothes_src = resolve_diffuse(clothes_mat)
        clothes_dst = vdir / "clothes.jpg"
        grade_character(clothes_src, clothes_dst, v.get("clothes_grade", {}), "clothes", "", seed + 2, args.size)
        entry["clothes"] = str(clothes_dst)

        # shoes (also stored under clothes/)
        shoes_dir = assets / "clothes" / v["shoes"]
        shoes_mat = shoes_dir / f"{v['shoes']}.mhmat"
        shoes_src = resolve_diffuse(shoes_mat)
        shoes_dst = vdir / "shoes.jpg"
        grade_character(shoes_src, shoes_dst, v.get("shoes_grade", {}), "shoes", "", seed + 3, 256)
        entry["shoes"] = str(shoes_dst)

        # hair: source is the black_brown diffuse fetched earlier; recolored per variant tone
        hair_dir = assets / "hair" / v["hair"]
        hair_candidates = [hair_dir / f"{v['hair']}_diffuse.png", hair_dir / "materials" / f"{v['hair']}_diffuse_black_brown.png"]
        hair_src = next((p for p in hair_candidates if p.exists()), None)
        if hair_src is None:
            hs = sorted(hair_dir.glob("materials/*black*.png"))
            hair_src = hs[0] if hs else sorted(hair_dir.glob("*.png"))[0]
        hair_dst = vdir / "hair.png"
        grade_character(hair_src, hair_dst, {}, "hair", str(v.get("hair_tone", "black")), seed + 4, args.size)
        entry["hair"] = str(hair_dst)

        # eyebrows (recolour to match hair; small texture kept at 256)
        eyebrow_src = assets / "eyebrows" / "eyebrow001" / "eyebrow001.png"
        if eyebrow_src.exists():
            eb_dst = out / "eyebrows" / f"eyebrow_{v.get('hair_tone', 'black')}.png"
            if not eb_dst.exists():
                grade_character(eyebrow_src, eb_dst, {}, "eyebrow", str(v.get("hair_tone", "black")), 17, 256)
            entry["eyebrow"] = str(eb_dst)
        manifest["variants"][vid] = entry
        print(f"[tex] {vid}: skin/clothes/shoes/hair ok")

    for name, spec in lib.get("materials", {}).items():
        dst = out / "materials" / f"{name}.jpg"
        make_material_texture(name, spec, dst)
        manifest["materials"][name] = str(dst)
        print(f"[tex] material {name} -> {dst.name}")

    (out / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[tex] manifest -> {out / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
