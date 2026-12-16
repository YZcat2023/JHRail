#!/usr/bin/env python3
"""Procedural seamless road PBR textures for JHRail.

Generates asphalt and gravel albedo / OpenGL normal / ORM / height maps.
Usage: python tools/gen_road_textures.py [--size 1024] [--seed 20261216]
All noise is periodic (torus) and all embeds wrap across the tile borders.
"""
from __future__ import annotations
import argparse
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "textures" / "road"


def wrap_blur(a: np.ndarray, sigma: float) -> np.ndarray:
    if sigma <= 0.0:
        return a.copy()
    h, w = a.shape
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.fftfreq(w)[None, :]
    g = np.exp(-2.0 * (np.pi ** 2) * (sigma ** 2) * (fx * fx + fy * fy))
    return np.fft.ifft2(np.fft.fft2(a) * g).real.astype(np.float32)


def tile_noise(n: int, cells: int, rng: np.random.Generator) -> np.ndarray:
    cells = max(1, int(cells))
    lattice = rng.random((cells, cells), dtype=np.float32)
    xs = np.arange(n, dtype=np.float32) * (cells / float(n))
    i0 = np.floor(xs).astype(np.int32)
    f = xs - i0
    f = f * f * (3.0 - 2.0 * f)
    a = i0 % cells
    b = (i0 + 1) % cells
    v00 = lattice[a[:, None], a[None, :]]
    v10 = lattice[a[:, None], b[None, :]]
    v01 = lattice[b[:, None], a[None, :]]
    v11 = lattice[b[:, None], b[None, :]]
    top = v00 * (1.0 - f[None, :]) + v10 * f[None, :]
    bot = v01 * (1.0 - f[None, :]) + v11 * f[None, :]
    return (top * (1.0 - f[:, None]) + bot * f[:, None]).astype(np.float32)


def fbm(n: int, base_cells: int, octaves: int, rng: np.random.Generator,
        gain: float = 0.5, lacunarity: float = 2.0) -> np.ndarray:
    total = np.zeros((n, n), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    cells = float(base_cells)
    for _ in range(octaves):
        total += tile_noise(n, int(round(cells)), rng) * amp
        norm += amp
        amp *= gain
        cells *= lacunarity
    return total / max(norm, 1e-6)


def normalize01(a: np.ndarray) -> np.ndarray:
    lo = float(a.min())
    hi = float(a.max())
    return ((a - lo) / max(hi - lo, 1e-6)).astype(np.float32)


def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def normal_from_height(h: np.ndarray, strength: float) -> np.ndarray:
    # Row index grows downward. OpenGL normal maps use +Y (green) pointing up,
    # which equals +dh/d(row) for a heightfield z = h(x, row).
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5
    dy_row = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5
    nx = -dx * strength
    ny = dy_row * strength
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + 1.0)
    rgb = np.empty((h.shape[0], h.shape[1], 3), dtype=np.float32)
    rgb[..., 0] = nx * inv * 0.5 + 0.5
    rgb[..., 1] = ny * inv * 0.5 + 0.5
    rgb[..., 2] = inv * 0.5 + 0.5
    return np.clip(rgb, 0.0, 1.0)


def save_rgb(name: str, arr: np.ndarray) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    u8 = np.clip(np.rint(arr * 255.0), 0, 255).astype(np.uint8)
    Image.fromarray(u8, "RGB").save(OUT / name, optimize=True)


def save_gray(name: str, arr: np.ndarray) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    u8 = np.clip(np.rint(arr * 255.0), 0, 255).astype(np.uint8)
    Image.fromarray(u8, "L").save(OUT / name, optimize=True)


def ao_from_height(h: np.ndarray, radius_px: float, depth: float) -> np.ndarray:
    blur = wrap_blur(h, radius_px)
    cavity = np.maximum(blur - h, 0.0)
    return np.clip(1.0 - cavity * depth, 0.38, 1.0).astype(np.float32)


def add_cracks(h: np.ndarray, rng: np.random.Generator, n: int, count: int) -> np.ndarray:
    out = h.copy()
    for _ in range(count):
        y = rng.uniform(0, n)
        x = rng.uniform(0, n)
        ang = rng.uniform(0, np.pi * 2.0)
        steps = int(rng.uniform(n * 0.05, n * 0.24))
        wander = rng.uniform(-0.10, 0.10)
        for k in range(steps):
            ix = int(x) % n
            iy = int(y) % n
            depth = 0.60 + 0.40 * np.sin(np.pi * k / max(steps - 1, 1))
            out[iy, ix] -= float(depth)
            out[(iy + 1) % n, ix] -= float(depth * 0.35)
            ang += wander + rng.normal(0.0, 0.09)
            x += np.cos(ang) * 1.15
            y += np.sin(ang) * 1.15
    return out


def make_asphalt(n: int, rng: np.random.Generator) -> None:
    base = fbm(n, 5, 6, rng, 0.56)
    mid = fbm(n, 24, 5, rng, 0.56)
    fine = fbm(n, 120, 4, rng, 0.58)
    micro = rng.random((n, n), dtype=np.float32)

    # Aggregate chips: sparse periodic impulses blurred at several grain sizes.
    stone = np.zeros((n, n), dtype=np.float32)
    for density, sigma, gain in ((0.020, 1.05, 0.55), (0.011, 1.75, 0.72), (0.0045, 2.9, 0.55)):
        imp = (rng.random((n, n), dtype=np.float32) < density).astype(np.float32)
        imp *= rng.uniform(0.45, 1.0, (n, n)).astype(np.float32)
        b = wrap_blur(imp, sigma)
        b /= max(float(b.max()), 1e-5)
        stone = np.maximum(stone, b * gain)
    stone = normalize01(stone)
    binder = smoothstep(0.42, 0.68, fbm(n, 7, 4, rng, 0.55))
    worn = smoothstep(0.36, 0.74, base) * (1.0 - binder * 0.45)

    h = 0.32 * base + 0.20 * mid + 0.12 * fine + 0.06 * (micro - 0.5) + 0.62 * stone
    h_before = h.copy()
    h = add_cracks(h, rng, n, 18)
    crack = np.clip(h_before - h, 0.0, 1.0)
    h = normalize01(wrap_blur(h, 0.45))

    gray = 0.090 + 0.055 * binder + 0.150 * stone + 0.035 * fine + 0.030 * base + 0.022 * worn
    gray -= crack * 0.10
    # Slightly cooler fresh bitumen, warmer weathered fines.
    alb = np.empty((n, n, 3), dtype=np.float32)
    alb[..., 0] = gray * (0.965 + 0.030 * worn)
    alb[..., 1] = gray * (0.985 + 0.015 * worn)
    alb[..., 2] = gray * (1.035 - 0.020 * worn)
    alb += (stone[..., None] - 0.35) * np.array([0.016, 0.014, 0.011], dtype=np.float32)

    rough = np.clip(0.865 + 0.085 * (stone - 0.4) - 0.105 * binder + 0.035 * (fine - 0.5), 0.70, 0.975)
    ao = np.clip(ao_from_height(h, 4.5, 3.0) - crack * 0.42, 0.38, 1.0)
    nrm = normal_from_height(h, 20.0)
    orm = np.stack([ao, rough, np.zeros_like(rough)], axis=-1)

    save_rgb("asphalt_albedo.png", alb)
    save_rgb("asphalt_normal.png", nrm)
    save_rgb("asphalt_orm.png", orm)
    save_gray("asphalt_height.png", h)
    print("asphalt:", OUT / "asphalt_albedo.png")


def stamp_stone(stone_h: np.ndarray, stone_c: np.ndarray, stone_id: np.ndarray,
                n: int, cx: float, cy: float, rx: float, ry: float, angle: float,
                hval: float, color: np.ndarray, sid: float) -> None:
    rad = int(np.ceil(max(rx, ry))) + 2
    x0 = int(round(cx)) - rad
    y0 = int(round(cy)) - rad
    xs = np.arange(x0, x0 + rad * 2 + 1)
    ys = np.arange(y0, y0 + rad * 2 + 1)
    dx = (xs[None, :] - cx).astype(np.float32)
    dy = (ys[:, None] - cy).astype(np.float32)
    ca, sa = np.cos(angle), np.sin(angle)
    u = (dx * ca + dy * sa) / rx
    v = (-dx * sa + dy * ca) / ry
    r2 = u * u + v * v
    # Subtle irregular edge rather than perfect ellipses.
    edge = 1.0 + 0.08 * np.sin(np.arctan2(v, u) * 5.0 + sid * 2.7)
    dome = np.sqrt(np.clip(1.0 - r2 * edge, 0.0, 1.0))
    dome = (dome ** 0.58) * hval
    if float(dome.max()) <= 1e-5:
        return
    yy = ys % n
    xx = xs % n
    iy = yy[:, None]
    ix = xx[None, :]
    cur = stone_h[iy, ix]
    take = dome > cur
    if not np.any(take):
        return
    stone_h[iy, ix] = np.where(take, dome, cur)
    stone_id[iy, ix] = np.where(take, sid, stone_id[iy, ix])
    for ch in range(3):
        stone_c[..., ch][iy, ix] = np.where(take, color[ch], stone_c[..., ch][iy, ix])


def make_gravel(n: int, rng: np.random.Generator) -> None:
    dust_big = fbm(n, 7, 5, rng, 0.58)
    dust_fine = fbm(n, 72, 4, rng, 0.58)
    micro = rng.random((n, n), dtype=np.float32)

    stone_h = np.zeros((n, n), dtype=np.float32)
    stone_c = np.zeros((n, n, 3), dtype=np.float32)
    stone_id = np.zeros((n, n), dtype=np.float32)

    # Large stones first, then pebbles fill gaps; coordinates wrap across tile borders.
    specs = []
    for _ in range(int(520 * (n / 1024.0) ** 2)):
        rad = float(np.clip(rng.lognormal(2.20, 0.36), 6.0, 27.0)) * n / 1024.0
        specs.append((rad, 0.78, 0.96))
    for _ in range(int(1700 * (n / 1024.0) ** 2)):
        rad = float(rng.uniform(3.6, 9.0)) * n / 1024.0
        specs.append((rad, 0.56, 0.86))
    for _ in range(int(2500 * (n / 1024.0) ** 2)):
        rad = float(rng.uniform(1.9, 4.5)) * n / 1024.0
        specs.append((rad, 0.38, 0.72))
    for i, (rad, hlo, hhi) in enumerate(specs):
        rx = rad * float(rng.uniform(0.78, 1.35))
        ry = rad * float(rng.uniform(0.58, 1.0))
        angle = float(rng.uniform(0, np.pi))
        cx = float(rng.uniform(0, n))
        cy = float(rng.uniform(0, n))
        hval = float(rng.uniform(hlo, hhi))
        tint = rng.random()
        if tint < 0.42:  # cool limestone / concrete grey
            base_col = np.array([0.36, 0.37, 0.37], dtype=np.float32) * rng.uniform(0.70, 1.12)
        elif tint < 0.78:  # warm sandstone / quartz
            base_col = np.array([0.46, 0.41, 0.34], dtype=np.float32) * rng.uniform(0.72, 1.10)
        else:  # darker basalt / wet flint
            base_col = np.array([0.24, 0.25, 0.27], dtype=np.float32) * rng.uniform(0.72, 1.15)
        base_col *= rng.uniform(0.88, 1.08, 3).astype(np.float32)
        stamp_stone(stone_h, stone_c, stone_id, n, cx, cy, rx, ry, angle, hval, base_col, float(i + 1))

    # Per-stone speckle (hash-like value driven by id and micro noise).
    speck = (micro - 0.5) * 0.055 + (np.sin(stone_id * 12.9898) * 43758.5453 % 1.0 - 0.5) * 0.045
    stone_mask = np.clip(stone_h * 1.6, 0.0, 1.0)
    stone_c += speck[..., None]
    # Fill deep gaps with compacted dusty soil.
    dust_col = np.empty((n, n, 3), dtype=np.float32)
    dust_v = 0.165 + 0.065 * dust_big + 0.035 * dust_fine + 0.020 * (micro - 0.5)
    dust_col[..., 0] = dust_v * 1.08
    dust_col[..., 1] = dust_v * 0.99
    dust_col[..., 2] = dust_v * 0.86

    h = np.clip(0.14 * dust_big + 0.07 * dust_fine + 0.035 * (micro - 0.5) + 0.74 * stone_h, 0.0, 1.0)
    h = normalize01(h)
    alb = dust_col * (1.0 - stone_mask[..., None]) + stone_c * stone_mask[..., None]
    # Slight darker shadow in stone crevices / under edges.
    ao = ao_from_height(h, 5.5, 2.6)
    alb *= (0.70 + 0.30 * ao[..., None])

    rough_stone = np.clip(0.855 + 0.06 * (micro - 0.5) - 0.045 * stone_h, 0.76, 0.95)
    rough = (0.955 * (1.0 - stone_mask) + rough_stone * stone_mask).astype(np.float32)
    nrm = normal_from_height(h, 30.0)
    orm = np.stack([ao, np.clip(rough, 0.72, 0.985), np.zeros_like(rough)], axis=-1)

    save_rgb("gravel_albedo.png", alb)
    save_rgb("gravel_normal.png", nrm)
    save_rgb("gravel_orm.png", orm)
    save_gray("gravel_height.png", h)
    print("gravel:", OUT / "gravel_albedo.png")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--seed", type=int, default=20261216)
    args = ap.parse_args()
    n = int(args.size)
    rng_a = np.random.default_rng(args.seed)
    rng_g = np.random.default_rng(args.seed + 971)
    make_asphalt(n, rng_a)
    make_gravel(n, rng_g)


if __name__ == "__main__":
    main()

