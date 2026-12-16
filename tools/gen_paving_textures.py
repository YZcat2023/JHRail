#!/usr/bin/env python3
"""Generate the 4x2 weathered concrete paving atlas for JHRail sidewalks.

Usage: python tools/gen_paving_textures.py [--size 512] [--seed 20261217]
Outputs albedo / OpenGL normal / ORM / height PNGs in assets/textures/paving.
The atlas contains ochre ribbed tiles, blue/green/red ring-and-lattice tiles,
plain/scored grey concrete, cream ribs and an older worn ochre tile.
"""
from __future__ import annotations
import argparse
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "textures" / "paving"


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


def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def c(c0, c1, c2):
    return np.array([c0, c1, c2], dtype=np.float32)


def rib_pattern(X: np.ndarray, Y: np.ndarray, count: int, duty: float = 0.56):
    # Raised ribs have rounded ends, as on the reference ochre/cream pavers.
    ph = (X + 1.0) * 0.5 * count + 0.5
    f = ph - np.floor(ph)
    stripe = smoothstep(0.05, 0.12, f) * (1.0 - smoothstep(duty - 0.07, duty, f))
    end_cap = 1.0 - smoothstep(0.78, 0.98, np.abs(Y))
    plateau = (stripe * end_cap).astype(np.float32)
    return plateau, (1.0 - plateau).astype(np.float32)


def lines_mask(dist: np.ndarray, width: float) -> np.ndarray:
    return (1.0 - smoothstep(width * 0.35, width, np.abs(dist))).astype(np.float32)


def ring_mask(r: np.ndarray, radius: float, width: float) -> np.ndarray:
    return (1.0 - smoothstep(width * 0.32, width, np.abs(r - radius))).astype(np.float32)


def make_cell(style: int, n: int, rng: np.random.Generator):
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    u = (xx + 0.5) / float(n) * 2.0 - 1.0
    v = (yy + 0.5) / float(n) * 2.0 - 1.0
    cloud = fbm(n, 4, 5, rng, 0.55)
    mid = fbm(n, 15, 4, rng, 0.52)
    fine = rng.random((n, n), dtype=np.float32)
    r = np.sqrt(u * u + v * v)
    groove = np.zeros((n, n), dtype=np.float32)
    relief = np.full((n, n), 0.74, dtype=np.float32)
    dirt_col = c(0.43, 0.42, 0.38)
    grout_strength = 1.0
    pattern_relief = 0.52

    if style == 0 or style == 5:  # ochre / cream ribbed concrete
        if style == 0:
            base = c(0.66, 0.43, 0.15) * (0.86 + 0.21 * cloud[..., None])
        else:
            base = c(0.77, 0.74, 0.64) * (0.82 + 0.22 * cloud[..., None])
        top, gr = rib_pattern(u, v, 6, 0.58)
        groove = gr
        relief = 0.30 + 0.58 * top
        # Small scored flecks along the ribs, like worn stamped concrete.
        fleck = smoothstep(0.72, 0.86, mid) * top
        base = base * (0.86 + 0.20 * top[..., None]) * (1.0 - 0.12 * fleck[..., None])
        relief -= fleck * 0.10
        pattern_relief = 0.58
    elif style == 1:  # blue central disc + concentric bands + corner lattice
        base = c(0.065, 0.36, 0.68) * (0.84 + 0.24 * cloud[..., None])
        g1 = ring_mask(r, 0.335, 0.060)
        g2 = ring_mask(r, 0.585, 0.064)
        g3 = ring_mask(r, 0.845, 0.060)
        grid = np.zeros((n, n), dtype=np.float32)
        for cut in (-0.70, -0.34, 0.34, 0.70):
            grid = np.maximum(grid, lines_mask(u - cut, 0.060))
            grid = np.maximum(grid, lines_mask(v - cut, 0.060))
        # Grid exists only in the four corner fields beyond the outer circle.
        grid *= smoothstep(0.80, 0.90, r)
        groove = np.maximum.reduce([g1, g2, g3, grid])
        # Centre disc and two annular bands are slightly proud of the mortar.
        relief = 0.82 - 0.58 * groove
        relief += 0.035 * smoothstep(0.56, 0.62, r) * (1.0 - smoothstep(0.84, 0.90, r))
    elif style == 2:  # green disc + concentric bands + corner brick lattice
        base = c(0.27, 0.53, 0.42) * (0.83 + 0.25 * cloud[..., None])
        g1 = ring_mask(r, 0.33, 0.060)
        g2 = ring_mask(r, 0.57, 0.064)
        g3 = ring_mask(r, 0.83, 0.058)
        grid = np.zeros((n, n), dtype=np.float32)
        for cut in (-0.70, -0.36, 0.36, 0.70):
            grid = np.maximum(grid, lines_mask(u - cut, 0.060))
            grid = np.maximum(grid, lines_mask(v - cut, 0.060))
        grid *= smoothstep(0.78, 0.88, r)
        # A faint inner score inside the disc is visible on the green version.
        g0 = ring_mask(r, 0.17, 0.042) * 0.38
        groove = np.maximum.reduce([g0, g1, g2, g3, grid])
        relief = 0.82 - 0.58 * groove
    elif style == 3:  # red/salmon disc + concentric bands + brick lattice
        base = c(0.58, 0.32, 0.28) * (0.82 + 0.26 * cloud[..., None])
        g1 = ring_mask(r, 0.34, 0.060)
        g2 = ring_mask(r, 0.59, 0.064)
        g3 = ring_mask(r, 0.86, 0.060)
        grid = np.zeros((n, n), dtype=np.float32)
        for cut in (-0.72, -0.36, 0.36, 0.72):
            grid = np.maximum(grid, lines_mask(u - cut, 0.060))
            grid = np.maximum(grid, lines_mask(v - cut, 0.060))
        grid *= smoothstep(0.81, 0.91, r)
        groove = np.maximum.reduce([g1, g2, g3, grid])
        relief = 0.80 - 0.56 * groove
    elif style == 4:  # plain aged grey paver with very faint scored circle
        base = c(0.47, 0.48, 0.46) * (0.80 + 0.28 * cloud[..., None])
        groove = ring_mask(r, 0.68, 0.045) * 0.24
        groove = np.maximum(groove, (lines_mask(u, 0.045) + lines_mask(v, 0.045)) * 0.16)
        relief = 0.68 - 0.20 * groove
        grout_strength = 0.34
    elif style == 6:  # dark grey disc + lattice, heavily worn
        base = c(0.36, 0.39, 0.40) * (0.78 + 0.28 * cloud[..., None])
        g1 = ring_mask(r, 0.34, 0.058)
        g2 = ring_mask(r, 0.59, 0.062)
        g3 = ring_mask(r, 0.86, 0.058)
        grid = np.zeros((n, n), dtype=np.float32)
        for cut in (-0.70, -0.35, 0.35, 0.70):
            grid = np.maximum(grid, lines_mask(u - cut, 0.058))
            grid = np.maximum(grid, lines_mask(v - cut, 0.058))
        grid *= smoothstep(0.81, 0.91, r)
        groove = np.maximum.reduce([g1, g2, g3, grid]) * 0.72
        relief = 0.78 - 0.46 * groove
        grout_strength = 0.64
    else:  # worn ochre grid + faint ring
        base = c(0.64, 0.44, 0.18) * (0.78 + 0.28 * cloud[..., None])
        grid = np.zeros((n, n), dtype=np.float32)
        for cut in (-0.48, 0.48):
            grid = np.maximum(grid, lines_mask(u - cut, 0.050))
            grid = np.maximum(grid, lines_mask(v - cut, 0.050))
        ring = ring_mask(r, 0.71, 0.050)
        groove = np.maximum(grid, ring) * 0.80
        relief = 0.72 - 0.42 * groove

    # Worn mortar sits in the grooves; it is gray-beige, not a black outline.
    dirt_amt = np.clip(groove * grout_strength * (0.62 + 0.34 * mid), 0.0, 1.0)
    color = base * (1.0 - dirt_amt[..., None] * 0.74) + dirt_col[None, None, :] * (dirt_amt[..., None] * 0.74)
    # Cement slurry haze, damp/algae patches and dirty edges.
    grime = smoothstep(0.38, 0.76, fbm(n, 6, 5, rng, 0.55))
    damp = smoothstep(0.55, 0.82, fbm(n, 3, 4, rng, 0.6))
    edge = 1.0 - smoothstep(0.0, 0.10, np.minimum(1.0 - np.abs(u), 1.0 - np.abs(v)))
    color *= (0.88 + 0.16 * cloud[..., None])
    color = color * (1.0 - 0.20 * grime[..., None]) + c(0.16, 0.18, 0.16)[None, None, :] * (0.075 * damp[..., None])
    color *= (1.0 - 0.22 * edge[..., None])
    # Aggregate pitting, chipped corners and a few hairline cracks.
    speck = (fine - 0.5) * 0.085
    color += speck[..., None]
    pits = (rng.random((n, n)) < 0.004).astype(np.float32)
    pits = np.clip(gaussian_filter(pits, 1.05) * 0.25, 0.0, 0.18)
    color *= (1.0 - pits[..., None] * 1.6)
    relief -= pits * 1.5
    cracks = np.zeros((n, n), dtype=np.float32)
    for _ in range(2):
        px, py = rng.uniform(0.12, 0.88) * n, rng.uniform(0.12, 0.88) * n
        ang = rng.uniform(0.0, np.pi * 2.0)
        for _k in range(int(rng.uniform(0.06, 0.16) * n)):
            ix, iy = int(px) % n, int(py) % n
            cracks[iy, ix] = 1.0
            ang += rng.normal(0.0, 0.16)
            px += np.cos(ang) * 1.05
            py += np.sin(ang) * 1.05
    cracks = np.clip(gaussian_filter(cracks, 0.5) * 1.8, 0.0, 1.0)
    color = color * (1.0 - cracks[..., None] * 0.55) + c(0.16, 0.15, 0.13)[None, None, :] * (cracks[..., None] * 0.32)
    relief -= cracks * 0.38
    relief += (fine - 0.5) * 0.050 + (mid - 0.5) * 0.085 - pits * 0.35
    # Each atlas cell has a narrow sealed/rounded edge; the dark joints live in geometry.
    border = 1.0 - smoothstep(0.010, 0.034, np.minimum(1.0 - np.abs(u), 1.0 - np.abs(v)))
    color *= (1.0 - 0.24 * border[..., None])
    relief -= border * 0.26
    rough = np.clip(0.74 + 0.14 * (1.0 - relief) + 0.11 * grime - 0.06 * (1.0 - cloud), 0.60, 0.96).astype(np.float32)
    return np.clip(color, 0.02, 0.96).astype(np.float32), relief.astype(np.float32), rough


def normal_from_height(h: np.ndarray, strength: float) -> np.ndarray:
    hp = np.pad(h, 1, mode="edge")
    dx = (hp[1:-1, 2:] - hp[1:-1, :-2]) * 0.5
    dy_row = (hp[2:, 1:-1] - hp[:-2, 1:-1]) * 0.5
    nx = -dx * strength
    ny = dy_row * strength
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + 1.0)
    out = np.empty((h.shape[0], h.shape[1], 3), dtype=np.float32)
    out[..., 0] = nx * inv * 0.5 + 0.5
    out[..., 1] = ny * inv * 0.5 + 0.5
    out[..., 2] = inv * 0.5 + 0.5
    return np.clip(out, 0.0, 1.0)


def save_rgb(name: str, arr: np.ndarray) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    u8 = np.clip(np.rint(arr * 255.0), 0, 255).astype(np.uint8)
    Image.fromarray(u8, "RGB").save(OUT / name, optimize=True)


def save_gray(name: str, arr: np.ndarray) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    lo, hi = float(arr.min()), float(arr.max())
    u8 = np.clip(np.rint((arr - lo) / max(hi - lo, 1e-5) * 255.0), 0, 255).astype(np.uint8)
    Image.fromarray(u8, "L").save(OUT / name, optimize=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=512)
    ap.add_argument("--seed", type=int, default=20261217)
    args = ap.parse_args()
    n = max(128, int(args.size))
    rng = np.random.default_rng(args.seed)
    cols, rows = 4, 2
    albedo = np.zeros((rows * n, cols * n, 3), dtype=np.float32)
    normal = np.zeros((rows * n, cols * n, 3), dtype=np.float32)
    orm = np.zeros((rows * n, cols * n, 3), dtype=np.float32)
    height = np.zeros((rows * n, cols * n), dtype=np.float32)
    for style in range(cols * rows):
        col, row = style % cols, style // cols
        color, rel, rough = make_cell(style, n, rng)
        soft = gaussian_filter(rel, 2.2)
        cavity = np.clip((soft - rel) * 2.6, 0.0, 0.55)
        ao = np.clip(0.94 - cavity, 0.40, 1.0)
        sl = (slice(row * n, (row + 1) * n), slice(col * n, (col + 1) * n))
        albedo[sl] = color
        normal[sl] = normal_from_height(rel, 8.5)
        orm[sl + (0,)] = ao
        orm[sl + (1,)] = rough
        orm[sl + (2,)] = 0.0
        height[sl] = rel
    save_rgb("paving_atlas_albedo.png", albedo)
    save_rgb("paving_atlas_normal.png", normal)
    save_rgb("paving_atlas_orm.png", orm)
    save_gray("paving_atlas_height.png", height)
    print(f"[paving] generated {cols*rows} tiles at {n}px/cell -> {OUT}")


if __name__ == "__main__":
    main()
