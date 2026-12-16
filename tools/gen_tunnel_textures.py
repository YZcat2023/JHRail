#!/usr/bin/env python3
"""Procedural tileable PBR textures for JHRail tunnel portals.

Generates albedo / OpenGL normal / roughness maps for:
  - masonry: weathered coursed stone blocks (photo 1 style)
  - arch_stone: pale dressed stone trim / voussoirs
  - concrete: cast-in-place weathered concrete with formwork seams and tie holes
Run from the project root:
    python -X utf8 tools/gen_tunnel_textures.py
"""
from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "textures" / "tunnel"
N = 1024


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
    return (total / max(norm, 1e-6)).astype(np.float32)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / np.maximum(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def normal_from_height(h: np.ndarray, strength: float) -> np.ndarray:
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


def make_rows(rng: np.random.Generator, rows: int, cols_per_row: int,
              stagger: bool = True):
    """Return per-pixel (row, block index, joint distance in px)."""
    n = N
    yy, xx = np.mgrid[0:n, 0:n]
    row_h = n // rows
    row = np.clip(yy // row_h, 0, rows - 1)
    y_in = yy - row * row_h
    dy = np.minimum(y_in, row_h - y_in).astype(np.float32)
    # Periodic wavy horizontal joints are avoided: masonry courses are straight;
    # only a sub-pixel rough edge is applied through the height noise.
    block_id = np.zeros((n, n), dtype=np.int32)
    dx = np.zeros((n, n), dtype=np.float32)
    max_id = 0
    for r in range(rows):
        widths = rng.uniform(0.78, 1.24, cols_per_row).astype(np.float32)
        widths /= float(widths.sum())
        edges = np.concatenate([[0.0], np.cumsum(widths) * n]).astype(np.float32)
        shift = 0.5 * n / cols_per_row if (stagger and r % 2 == 1) else 0.0
        # Shift the boundary pattern and wrap it around the tile.
        all_edges = np.sort(np.mod(edges[:-1] + shift, n)).astype(np.float32)
        lo = np.concatenate([[0.0], all_edges])
        hi = np.concatenate([all_edges, [n]])
        # Merge any zero-width edge (happens when shift lands an edge exactly on 0).
        keep = (hi - lo) > 0.5
        lo = lo[keep]
        hi = hi[keep]
        seg_count = lo.size
        xs = xx[0].astype(np.float32)
        idx = np.searchsorted(hi, xs, side="left")
        idx = np.clip(idx, 0, seg_count - 1)
        for c in range(seg_count):
            m = idx == c
            if not np.any(m):
                continue
            left = lo[c]
            right = hi[c]
            d = np.minimum(xs[m] - left, right - xs[m])
            block_id[r * row_h:(r + 1) * row_h, m] = max_id + c
            dx[r * row_h:(r + 1) * row_h, m] = d
        max_id += seg_count
    return row, block_id, dx, dy, max_id


def masonry_textures(name: str, seed: int, rows: int, cols: int,
                     palette: list[list[float]], joint_px: float,
                     normal_strength: float, mortar_color: list[float],
                     stain_amount: float, roughness_base: float) -> None:
    rng = np.random.default_rng(seed)
    row, block_id, dx, dy, max_id = make_rows(rng, rows, cols, stagger=True)
    joint_dist = np.minimum(dx, dy)
    edge = smoothstep(joint_px * 0.55, joint_px * 2.6, joint_dist)
    # Slight rounded/chipped block edges.
    chip = fbm(N, 40, 4, rng, 0.55)
    edge_hi = smoothstep(joint_px * 0.6, joint_px * 3.0 + 5.0 * chip, joint_dist)
    edge = np.clip(0.65 * edge + 0.35 * edge_hi, 0.0, 1.0)

    rand_a = rng.random(max_id + 1).astype(np.float32)
    rand_b = rng.random(max_id + 1).astype(np.float32)
    rand_c = rng.uniform(0.82, 1.16, max_id + 1).astype(np.float32)
    ba = rand_a[block_id]
    bb = rand_b[block_id]

    macro = fbm(N, 4, 5, rng, 0.54)
    mid = fbm(N, 18, 5, rng, 0.56)
    fine = fbm(N, 96, 4, rng, 0.58)
    grain = rng.random((N, N), dtype=np.float32)
    pits = (rng.random((N, N), dtype=np.float32) < 0.012).astype(np.float32)
    pits = wrap_blur(pits, 1.4)
    pits /= max(float(pits.max()), 1e-6)

    # Height: block faces proud of recessed mortar joints.
    surface = 0.55 * mid + 0.28 * fine + 0.10 * grain + 0.07 * macro
    face_h = 0.80 + 0.09 * (bb - 0.5) + 0.10 * (surface - 0.5) - 0.06 * pits
    mortar_h = 0.20 + 0.06 * fine
    h = mortar_h + (face_h - mortar_h) * edge
    h = 0.65 * h + 0.35 * wrap_blur(h, 0.8)
    h = (h - h.min()) / max(float(h.max() - h.min()), 1e-5)

    nrm = normal_from_height(h, normal_strength)

    # Albedo from block palette + per-block variation + weathering.
    pal = np.array(palette, dtype=np.float32)
    pi = np.minimum((bb * len(palette)).astype(np.int32), len(palette) - 1)
    base = pal[pi]
    base = base * (0.88 + 0.22 * ba[..., None]) * rand_c[block_id][..., None]
    # subtle warm/cool face mottling
    base *= (0.90 + 0.20 * mid[..., None])
    base += (fine[..., None] - 0.5) * 0.045
    base *= (0.95 + 0.10 * grain[..., None])
    # Damp/soot vertical streaks along mortar and faces.
    streak_noise = wrap_blur(rng.random((N, N), dtype=np.float32), 1.0)
    # Stretch vertically by sampling a low horizontal frequency field.
    streak = fbm(N, 30, 4, rng, 0.55)
    streak = wrap_blur(streak, 2.0)
    dark = smoothstep(0.55, 0.85, streak) * stain_amount
    base *= (1.0 - 0.42 * dark[..., None])
    # Grime collects near joints.
    grime = (1.0 - edge) * 0.55 + smoothstep(0.30, 0.05, joint_dist / (joint_px * 3.0)) * 0.22
    base = base * (1.0 - 0.58 * grime[..., None]) + np.array(mortar_color, dtype=np.float32) * (0.68 * grime[..., None])
    # Occasional moss/lichen patches in joints.
    lichen = smoothstep(0.62, 0.86, fbm(N, 7, 4, rng, 0.55)) * stain_amount
    base = base * (1.0 - 0.22 * lichen[..., None]) + np.array([0.30, 0.34, 0.20], dtype=np.float32) * (0.22 * lichen[..., None])
    base = np.clip(base, 0.0, 1.0).astype(np.float32)

    # Roughness: mortar rough, stone faces slightly smoother but still matte.
    rough = roughness_base + 0.09 * (1.0 - edge) + 0.05 * (fine - 0.5) - 0.07 * dark + 0.04 * pits
    rough = np.clip(rough, 0.62, 0.99).astype(np.float32)

    save_rgb(f"{name}_albedo.png", base)
    save_rgb(f"{name}_normal.png", nrm)
    save_gray(f"{name}_rough.png", rough)


def concrete_textures(name: str, seed: int, light: bool, weather: float) -> None:
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:N, 0:N]
    u = xx.astype(np.float32) / N
    v = yy.astype(np.float32) / N

    macro = fbm(N, 3, 5, rng, 0.56)
    mid = fbm(N, 9, 5, rng, 0.56)
    fine = fbm(N, 42, 4, rng, 0.58)
    grain = rng.random((N, N), dtype=np.float32)

    # 2x2 formwork panels: thin recessed seams with slight relief.
    panel = 2
    pu = np.abs(((u * panel) % 1.0) - 0.5) * 2.0  # 1 at center, 0 at seam
    pv = np.abs(((v * panel) % 1.0) - 0.5) * 2.0
    seam_dist = np.minimum(1.0 - pu, 1.0 - pv)  # 0 at seam
    seam_w = 0.010 if not light else 0.006
    seam = 1.0 - smoothstep(0.0, seam_w, seam_dist)

    # Form tie holes: 4x4 per panel grid => 8x8 across the tile, small conical pits.
    hole_grid = 8
    hu = np.abs(((u * hole_grid + 0.5) % 1.0) - 0.5) * (N / hole_grid)
    hv = np.abs(((v * hole_grid + 0.5) % 1.0) - 0.5) * (N / hole_grid)
    hr = np.sqrt(hu * hu + hv * hv)
    hole_radius = 5.2 if not light else 2.4
    hole = 1.0 - smoothstep(hole_radius * 0.55, hole_radius * 1.35, hr)
    # small darker water/rust ring around ties on weathered concrete
    ring = np.exp(-((hr - hole_radius * 1.8) / (hole_radius * 1.3)) ** 2)

    pores = (rng.random((N, N), dtype=np.float32) < 0.03).astype(np.float32)
    pores = wrap_blur(pores, 1.1)
    pores /= max(float(pores.max()), 1e-6)
    hairlines = np.zeros((N, N), dtype=np.float32)
    for _ in range(7 if weather > 0.4 else 3):
        y = rng.uniform(0, N)
        x = rng.uniform(0, N)
        ang = rng.uniform(0, np.pi * 2)
        steps = int(rng.uniform(N * 0.04, N * 0.16))
        for k in range(steps):
            ix = int(x) % N
            iy = int(y) % N
            hairlines[iy, ix] = max(hairlines[iy, ix], 0.7 * np.sin(np.pi * k / steps))
            ang += rng.normal(0, 0.10)
            x += np.cos(ang) * 1.0
            y += np.sin(ang) * 1.0
    hairlines = wrap_blur(hairlines, 0.45)
    hairlines /= max(float(hairlines.max()), 1e-6)

    # Height: mild panel-to-panel offset + seams, tie holes, pores.
    panel_rand = rng.uniform(-0.012, 0.012, (panel, panel)).astype(np.float32)
    pidx_u = np.clip((u * panel).astype(np.int32), 0, panel - 1)
    pidx_v = np.clip((v * panel).astype(np.int32), 0, panel - 1)
    relief = panel_rand[pidx_v, pidx_u]
    h = 0.62 + relief + 0.035 * (macro - 0.5) + 0.025 * (mid - 0.5) + 0.012 * (fine - 0.5)
    h += 0.010 * (grain - 0.5)
    h -= 0.115 * seam + 0.15 * hole + 0.035 * pores + 0.055 * hairlines
    h = wrap_blur(h.astype(np.float32), 0.55)
    h = (h - h.min()) / max(float(h.max() - h.min()), 1e-5)
    nrm = normal_from_height(h, 8.5 if light else 11.0)

    # Albedo base: weathered warm cast concrete.
    if light:
        tone = np.array([0.72, 0.70, 0.65], dtype=np.float32)
    else:
        tone = np.array([0.61, 0.585, 0.53], dtype=np.float32)
    alb = np.empty((N, N, 3), dtype=np.float32)
    mott = 0.84 + 0.30 * mid + 0.16 * (macro - 0.5) + 0.06 * (fine - 0.5)
    alb[...] = tone[None, None, :] * mott[..., None]
    # aggregate speckle
    alb += (pores[..., None] - 0.35) * 0.07
    # panel tone variation
    alb *= (1.0 + panel_rand[pidx_v, pidx_u][..., None] * 5.0)
    # Vertical rain streaks / soot (sample smooth 1D noise stretched down columns).
    column = wrap_blur(rng.random((1, N), dtype=np.float32), 6.0).reshape(N).astype(np.float32)
    streak_tex = np.zeros((N, N), dtype=np.float32)
    streak_pat = fbm(N, 5, 4, rng, 0.55)
    drip = smoothstep(0.58, 0.86, (column[None, :] * 0.62 + streak_pat * 0.48).astype(np.float32))
    damp = smoothstep(0.42, 0.78, fbm(N, 4, 4, rng, 0.55))
    dark = np.clip((drip * 0.55 + damp * 0.45) * weather, 0.0, 1.0)
    alb *= (1.0 - 0.34 * dark[..., None])
    # grime in seams / around tie holes
    grime = seam * 0.45 + hole * 0.42 + ring * 0.22 * weather
    alb = alb * (1.0 - grime[..., None] * 0.72) + np.array([0.24, 0.235, 0.21], dtype=np.float32) * (grime[..., None] * 0.40)
    # slight rust trail under tie holes on weathered concrete
    if not light:
        rust = ring * smoothstep(0.35, 0.75, fbm(N, 6, 3, rng, 0.55)) * 0.18 * weather
        alb = alb * (1.0 - rust[..., None]) + np.array([0.46, 0.29, 0.16], dtype=np.float32) * rust[..., None]
    # pale green algae/lichen patches, mostly lower areas (periodic, subtle)
    lichen = smoothstep(0.66, 0.90, fbm(N, 6, 4, rng, 0.55)) * (0.30 if light else 0.20) * weather
    alb = alb * (1.0 - lichen[..., None] * 0.55) + np.array([0.34, 0.38, 0.25], dtype=np.float32) * (lichen[..., None] * 0.55)
    alb += (grain[..., None] - 0.5) * 0.025
    alb = np.clip(alb, 0.0, 1.0).astype(np.float32)

    rough = (0.80 if light else 0.86) + 0.07 * (fine - 0.5) + 0.04 * dark - 0.05 * (1.0 - pores) * 0.2 + 0.06 * grime
    rough = np.clip(rough, 0.62, 0.98).astype(np.float32)

    save_rgb(f"{name}_albedo.png", alb)
    save_rgb(f"{name}_normal.png", nrm)
    save_gray(f"{name}_rough.png", rough)


def main() -> None:
    # Coursed weathered ashlar/blocks: warm beige-grey with ochre and soot variation.
    masonry_textures(
        "masonry", seed=8617, rows=8, cols=6,
        palette=[
            [0.56, 0.50, 0.40], [0.62, 0.56, 0.45], [0.50, 0.47, 0.41],
            [0.66, 0.58, 0.44], [0.54, 0.49, 0.42], [0.60, 0.53, 0.41],
            [0.47, 0.44, 0.38],
        ],
        joint_px=5.0, normal_strength=15.0,
        mortar_color=[0.26, 0.245, 0.22], stain_amount=0.80, roughness_base=0.84,
    )
    # Pale dressed stone trim for voussoirs and copings.
    masonry_textures(
        "arch_stone", seed=4219, rows=4, cols=3,
        palette=[
            [0.74, 0.70, 0.60], [0.79, 0.74, 0.63], [0.70, 0.67, 0.58],
            [0.76, 0.71, 0.60], [0.68, 0.65, 0.57],
        ],
        joint_px=3.0, normal_strength=10.0,
        mortar_color=[0.34, 0.32, 0.28], stain_amount=0.45, roughness_base=0.80,
    )
    concrete_textures("concrete", seed=7315, light=False, weather=0.85)
    concrete_textures("concrete_light", seed=9473, light=True, weather=0.38)
    print("tunnel textures written to", OUT)


if __name__ == "__main__":
    main()
