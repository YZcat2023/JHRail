#!/usr/bin/env python3
"""Procedural weathered cast-in-place concrete PBR textures for JHRail.

Generates seamless concrete albedo / OpenGL normal / ORM / height maps for the
railway-road underpass frame bridges.  The generator is parametric: panel grid,
pore density, water staining, efflorescence, cracks and base tone all have
explicit parameters and can be changed from the command line.

Usage:
  python tools/gen_concrete_textures.py [--size 1024] [--seed 20261216]
      [--tone 0.48] [--panels-x 2] [--panels-y 4] [--stains 0.55]
      [--efflorescence 0.38] [--pores 1.0] [--cracks 0.55] [--out DIR]
"""
from __future__ import annotations
import argparse
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "textures" / "concrete"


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


def tile_noise_xy(n: int, cells_x: int, cells_y: int, rng: np.random.Generator) -> np.ndarray:
    """Periodic value noise with independent horizontal / vertical cell counts."""
    cells_x = max(1, int(cells_x))
    cells_y = max(1, int(cells_y))
    lattice = rng.random((cells_y, cells_x), dtype=np.float32)
    xs = np.arange(n, dtype=np.float32) * (cells_x / float(n))
    ys = np.arange(n, dtype=np.float32) * (cells_y / float(n))
    ix = np.floor(xs).astype(np.int32)
    iy = np.floor(ys).astype(np.int32)
    fx = xs - ix
    fy = ys - iy
    fx = fx * fx * (3.0 - 2.0 * fx)
    fy = fy * fy * (3.0 - 2.0 * fy)
    ax = ix % cells_x
    bx = (ix + 1) % cells_x
    ay = iy % cells_y
    by = (iy + 1) % cells_y
    v00 = lattice[ay[:, None], ax[None, :]]
    v10 = lattice[ay[:, None], bx[None, :]]
    v01 = lattice[by[:, None], ax[None, :]]
    v11 = lattice[by[:, None], bx[None, :]]
    top = v00 * (1.0 - fx[None, :]) + v10 * fx[None, :]
    bot = v01 * (1.0 - fx[None, :]) + v11 * fx[None, :]
    return (top * (1.0 - fy[:, None]) + bot * fy[:, None]).astype(np.float32)


def fbm(n: int, base_cells: int, octaves: int, rng: np.random.Generator,
        gain: float = 0.52, lacunarity: float = 2.0) -> np.ndarray:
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


def fbm_xy(n: int, cx: int, cy: int, octaves: int, rng: np.random.Generator,
           gain: float = 0.55) -> np.ndarray:
    total = np.zeros((n, n), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    mx = float(cx)
    my = float(cy)
    for _ in range(octaves):
        total += tile_noise_xy(n, int(round(mx)), int(round(my)), rng) * amp
        norm += amp
        amp *= gain
        mx *= 2.0
        my *= 2.0
    return total / max(norm, 1e-6)


def wrap_blur(a: np.ndarray, sigma: float) -> np.ndarray:
    if sigma <= 0.0:
        return a.copy()
    h, w = a.shape
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.fftfreq(w)[None, :]
    g = np.exp(-2.0 * (np.pi ** 2) * (sigma ** 2) * (fx * fx + fy * fy))
    return np.fft.ifft2(np.fft.fft2(a) * g).real.astype(np.float32)


def normalize01(a: np.ndarray) -> np.ndarray:
    lo = float(a.min())
    hi = float(a.max())
    return ((a - lo) / max(hi - lo, 1e-6)).astype(np.float32)


def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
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


def make_concrete(n: int, rng: np.random.Generator, args) -> None:
    # ------------------------------------------------------------ periodic fields
    # Large-scale cement mottling, mid-scale damp patches, fine aggregate grain.
    mottle = fbm(n, 3, 6, rng, 0.56)
    patch = fbm(n, 9, 5, rng, 0.58)
    fine = fbm(n, 64, 4, rng, 0.55)
    micro = rng.random((n, n), dtype=np.float32)

    # Formwork board seams: periodic grid plus slight board-to-board tone shifts.
    px = max(1, int(args.panels_x))
    py = max(1, int(args.panels_y))
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    ux = xx * (px / float(n))
    uy = yy * (py / float(n))
    seam_x = np.abs((ux % 1.0) - 0.5) * 2.0
    seam_y = np.abs((uy % 1.0) - 0.5) * 2.0
    # soft recessed joints ~ 1.8% of a panel, only partially filled with mortar
    seam_w = 0.035
    joint_x = 1.0 - smoothstep(0.0, seam_w, 1.0 - seam_x)
    joint_y = 1.0 - smoothstep(0.0, seam_w, 1.0 - seam_y)
    joints = np.clip(joint_x * 0.95 + joint_y * 0.95, 0.0, 1.0)
    # Each board gets its own subtle tone / grain bias, driven by a continuous periodic field
    # so the tile wraps seamlessly instead of stepping at the panel borders.
    board_tone = (tile_noise_xy(n, px, py, rng) - 0.5) * 2.0
    board_grain = fbm_xy(n, px * 3, py * 12, 3, rng, 0.55)

    # Bug holes / blowholes: sparse dark voids, mostly 1-4 px at 1024.
    scale = n / 1024.0
    pores = np.zeros((n, n), dtype=np.float32)
    pore_rng = np.random.default_rng(args.seed + 311)
    for count, sigma, gain in ((int(300 * args.pores), 1.15 * scale, 0.86),
                               (int(82 * args.pores), 2.25 * scale, 0.72),
                               (int(20 * args.pores), 3.6 * scale, 0.56)):
        for _ in range(max(1, count)):
            cx = float(pore_rng.uniform(0.0, n))
            cy = float(pore_rng.uniform(0.0, n))
            rad = float(pore_rng.uniform(1.0, 1.8)) * sigma
            r = int(np.ceil(rad * 3.0)) + 1
            ys = np.arange(int(round(cy)) - r, int(round(cy)) + r + 1)
            xs = np.arange(int(round(cx)) - r, int(round(cx)) + r + 1)
            dx = xs[None, :] - cx
            dy = ys[:, None] - cy
            d2 = dx * dx + dy * dy
            blob = np.exp(-d2 / (2.0 * rad * rad)) * float(pore_rng.uniform(0.55, 1.0)) * gain
            iy = ys % n
            ix = xs % n
            pores[iy[:, None], ix[None, :]] = np.maximum(pores[iy[:, None], ix[None, :]], blob)
    pores = np.clip(pores, 0.0, 1.0)

    # Vertical rain/runoff streaks: stretched noise around the wrap seam.
    # tiles horizontally, so use small x-cell count and high y-cell count.
    streak_a = fbm_xy(n, 7, 2, 4, rng, 0.58)
    streak_b = fbm_xy(n, 17, 3, 3, rng, 0.55)
    streak = normalize01(streak_a * 0.72 + streak_b * 0.28)
    streak_mask = smoothstep(0.50, 0.92, streak)
    # Occasional narrow darker drip lines.
    drip_base = fbm_xy(n, 34, 2, 2, rng, 0.5)
    drips = smoothstep(0.78, 0.98, drip_base) * 0.62

    # Efflorescence / lime leaching: pale cloudy blooms and edge crusting.
    bloom = fbm(n, 5, 5, rng, 0.56)
    bloom_mask = smoothstep(0.58, 0.86, bloom) * args.efflorescence
    crust_base = fbm_xy(n, 12, 11, 4, rng, 0.55)
    crust_mask = smoothstep(0.66, 0.93, crust_base) * args.efflorescence * 0.72

    # Fine hairline cracks: random walk paths with soft darkness and cavity.
    crack = np.zeros((n, n), dtype=np.float32)
    crack_rng = np.random.default_rng(args.seed + 977)
    n_cracks = int(round(7 * args.cracks))
    for _ in range(n_cracks):
        x = float(crack_rng.uniform(0.0, n))
        y = float(crack_rng.uniform(0.0, n))
        ang = float(crack_rng.uniform(0.0, np.pi * 2.0))
        steps = int(crack_rng.uniform(n * 0.06, n * 0.26))
        wander = float(crack_rng.uniform(-0.075, 0.075))
        strength = float(crack_rng.uniform(0.45, 0.85))
        for k in range(steps):
            ix = int(x) % n
            iy = int(y) % n
            fade = np.sin(np.pi * k / max(steps - 1, 1)) ** 0.55
            v = strength * fade
            crack[iy, ix] = max(crack[iy, ix], v)
            crack[(iy + 1) % n, ix] = max(crack[(iy + 1) % n, ix], v * 0.28)
            crack[iy, (ix + 1) % n] = max(crack[iy, (ix + 1) % n], v * 0.24)
            ang += wander + float(crack_rng.normal(0.0, 0.075))
            x += np.cos(ang) * 1.15
            y += np.sin(ang) * 1.15
    crack = wrap_blur(crack, 0.55 * scale)
    crack = np.clip(crack * 1.25, 0.0, 1.0)

    # Slight vertical sag / pour wave in formwork (periodic horizontal bands).
    wave = np.sin(uy * np.pi * 2.0 + mottle * 0.7) * 0.5 + 0.5

    # ------------------------------------------------------------ height
    # Units arbitrary; keep relief subtle and physical (mm-to-cm scale).
    relief = (
        0.20 * mottle + 0.10 * patch + 0.085 * fine
        + 0.040 * (micro - 0.5)
        + 0.050 * board_grain + 0.022 * wave
        - 0.080 * joints
        - 0.27 * pores
        - 0.22 * crack
        + 0.020 * crust_mask
    )
    h = normalize01(relief)
    # For normal strength, normalized range is enough; keeps bump visible without plastic look.

    # ------------------------------------------------------------ albedo (sRGB-ish)
    tone = float(args.tone)
    # Weathered cement grey with a faint green-olive cast like damp rural concrete.
    base = np.empty((n, n, 3), dtype=np.float32)
    lum = (
        tone
        + 0.115 * (mottle - 0.5)
        + 0.060 * (patch - 0.5)
        + 0.040 * (fine - 0.5)
        + 0.024 * (micro - 0.5)
        + 0.030 * board_tone
        + 0.022 * (board_grain - 0.5)
        + 0.012 * (wave - 0.5)
    )
    # Darken damp/water streaks and mossy grime; keep vertical streaks soft.
    stain_amt = float(args.stains)
    lum -= stain_amt * (streak_mask * 0.095 + drips * 0.085)
    lum -= joints * 0.040
    lum -= pores * 0.095
    lum -= crack * 0.10
    lum += bloom_mask * 0.075 + crust_mask * 0.055
    base[..., 0] = lum * 0.985
    base[..., 1] = lum * 1.010
    base[..., 2] = lum * 0.955

    # Cool clean cement vs warm dirt patches, green algae in darker streaks.
    warm = smoothstep(0.42, 0.78, patch) * 0.035
    base[..., 0] += warm * 1.0
    base[..., 1] += warm * 0.72
    base[..., 2] += warm * 0.42
    green = stain_amt * (streak_mask * 0.032 + smoothstep(0.58, 0.96, patch) * 0.020)
    base[..., 1] += green * 0.55
    base[..., 0] -= green * 0.30
    base[..., 2] -= green * 0.42
    # Efflorescence is chalky off-white with low saturation.
    chalk_mask = np.clip(bloom_mask * 0.70 + crust_mask, 0.0, 1.0)
    chalk = chalk_mask[..., None]
    chalk_col = np.array([0.74, 0.75, 0.72], dtype=np.float32)
    base = base * (1.0 - chalk * 0.62) + chalk_col * (chalk * 0.62)
    # Pores exposed aggregate dark grey-brown.
    pore_col = np.array([0.24, 0.23, 0.21], dtype=np.float32)
    base = base * (1.0 - pores[..., None] * 0.64) + pore_col * (pores[..., None] * 0.64)
    # Board joints darker, slightly rusty shadow.
    joint_col = np.array([0.24, 0.23, 0.21], dtype=np.float32)
    base = base * (1.0 - joints[..., None] * 0.46) + joint_col * (joints[..., None] * 0.46)
    alb = np.clip(base, 0.035, 0.90)

    # ------------------------------------------------------------ roughness / AO
    # Rough cement 0.80-0.93; damp streaks slightly lower; chalky areas rougher.
    rough = (
        0.865
        + 0.055 * (fine - 0.5)
        + 0.035 * (mottle - 0.5)
        + 0.030 * pores
        - 0.070 * streak_mask * stain_amt
        - 0.035 * drips * stain_amt
        + 0.045 * chalk_mask
        + 0.025 * joints
    )
    rough = np.clip(rough, 0.68, 0.975)
    # AO from height cavities (pores, joints, cracks) + broad damp hollows.
    h_blur = wrap_blur(h, 3.5 * scale)
    cavity = np.clip(h_blur - h, 0.0, 1.0)
    ao = 1.0 - cavity * 2.6 - pores * 0.24 - joints * 0.24 - crack * 0.12
    ao = np.clip(ao, 0.34, 1.0)

    nrm = normal_from_height(h, 17.0)
    orm = np.stack([ao, rough, np.zeros_like(rough)], axis=-1)

    save_rgb("concrete_albedo.png", alb)
    save_rgb("concrete_normal.png", nrm)
    save_rgb("concrete_orm.png", orm)
    save_gray("concrete_height.png", h)
    print("concrete:", OUT / "concrete_albedo.png", "tone=%.2f stains=%.2f pores=%.2f cracks=%.2f" % (tone, stain_amt, args.pores, args.cracks))


def main() -> None:
    global OUT
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--seed", type=int, default=20261216)
    ap.add_argument("--tone", type=float, default=0.47)
    ap.add_argument("--panels-x", type=int, default=2)
    ap.add_argument("--panels-y", type=int, default=4)
    ap.add_argument("--stains", type=float, default=0.62)
    ap.add_argument("--efflorescence", type=float, default=0.42)
    ap.add_argument("--pores", type=float, default=1.0)
    ap.add_argument("--cracks", type=float, default=0.55)
    ap.add_argument("--out", type=str, default="")
    args = ap.parse_args()
    if args.out:
        OUT = Path(args.out)
    rng = np.random.default_rng(args.seed)
    make_concrete(int(args.size), rng, args)


if __name__ == "__main__":
    main()
