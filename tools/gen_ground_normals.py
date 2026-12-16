#!/usr/bin/env python3
"""Generate the tileable mid-scale ground detail normal map for JHRail terrain.

The terrain already carries a fine 2K photo normal (grass/bark/soil, ~1-13 cm at 8 m tiling)
and the mesh normals carry macro hills. This map fills the missing mid tier: metres to
decimetres of gentle ground undulation, tiled every 6 m in world triplanar space.

OpenGL-style (+Y up), 512x512, strictly tileable.
Run from the project root:
    python -X utf8 tools/gen_ground_normals.py
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image

# Height bands: (k_min, k_max, mode_count, spectral_falloff, weight) on a 512 px periodic tile.
# At a 6 m world tile: k=1..4 -> 1.5-6 m, k=4..12 -> 0.5-1.5 m, k=12..26 -> 0.23-0.5 m.
BANDS = [
    (1.0, 4.0, 22, 1.00, 2.20),
    (4.0, 12.0, 40, 0.85, 0.85),
    (12.0, 26.0, 56, 0.55, 0.22),
]
SEED = 7411
MAX_TILT_DEG = 34.0


def periodic_noise(n: int, rng: np.random.Generator, k_min: float, k_max: float,
                   count: int, falloff: float = 1.0) -> np.ndarray:
    y, x = np.mgrid[0:n, 0:n].astype(np.float64) / float(n)
    h = np.zeros((n, n), dtype=np.float64)
    for _ in range(count):
        ang = rng.uniform(0.0, math.tau)
        k = rng.uniform(k_min, k_max)
        kx = int(round(k * math.cos(ang)))
        ky = int(round(k * math.sin(ang)))
        if kx == 0 and ky == 0:
            kx = 1
        freq = max(1.0, math.hypot(kx, ky))
        amp = 1.0 / (freq ** falloff)
        phase = rng.uniform(0.0, math.tau)
        h += amp * np.sin(math.tau * (kx * x + ky * y) + phase)
    h -= h.mean()
    s = float(h.std())
    return h / s if s > 1e-9 else h


def height_to_normal(height: np.ndarray, max_tilt_deg: float, clip_percentile: float = 99.2) -> np.ndarray:
    gx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    gy_img = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    grad_mag = np.hypot(gx, gy_img)
    p = float(np.percentile(grad_mag, clip_percentile))
    gain = math.tan(math.radians(max_tilt_deg)) / max(p, 1e-6)
    nx = -gx * gain
    ny = gy_img * gain
    lim = math.tan(math.radians(max_tilt_deg))
    mag = np.hypot(nx, ny)
    soft = lim * np.tanh(mag / max(lim, 1e-6))
    factor = np.where(mag > 1e-9, soft / np.maximum(mag, 1e-9), 0.0)
    nx *= factor
    ny *= factor
    nz = np.sqrt(np.clip(1.0 - nx * nx - ny * ny, 0.0, 1.0))
    rgb = np.stack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="assets/textures/normals")
    parser.add_argument("--size", type=int, default=512)
    args = parser.parse_args()
    rng = np.random.default_rng(SEED)
    n = args.size
    scale = n / 512.0
    h = np.zeros((n, n), dtype=np.float64)
    for k_min, k_max, count, falloff, weight in BANDS:
        h += weight * periodic_noise(n, rng, k_min, k_max, count, falloff)
    rgb = height_to_normal(h, MAX_TILT_DEG)
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    path = out_dir / "ground_mid_nor_gl.png"
    Image.fromarray(np.round(rgb * 255.0).astype(np.uint8), "RGB").save(path, optimize=True)
    xy = np.hypot(rgb[..., 0] * 2.0 - 1.0, rgb[..., 1] * 2.0 - 1.0)
    tilt = np.degrees(np.arctan(xy))
    print(f"{path}: {n}x{n}, mean tilt {tilt.mean():.2f} deg, p95 {np.percentile(tilt, 95):.2f} deg, "
          f"max {tilt.max():.2f} deg")
    _ = scale


if __name__ == "__main__":
    main()
