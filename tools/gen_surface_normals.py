#!/usr/bin/env python3
"""Generate tileable, statistically uniform tangent-space normal maps for JHRail.

The height fields are isotropic Gaussian random fields produced by filtering white
noise in Fourier space.  They are strictly periodic (the FFT wraps), have no
directional streaks and contain no isolated one-off dents/cracks, so the bump
density is uniform across every tile and every profile.

The maps are OpenGL-style (+Y up), matching Godot's normal-map convention.
Run from the project root:
    python -X utf8 tools/gen_surface_normals.py
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image


def band_field(n: int, rng: np.random.Generator, k_lo: float, k_hi: float,
               slope: float = 0.0) -> np.ndarray:
    """Stationary isotropic periodic field using a smooth Fourier band filter.

    k_lo/k_hi are in cycles per tile.  The filter is Gaussian at both ends so
    there is no ring / streak from a hard cut-off.
    """
    white = rng.standard_normal((n, n))
    spec = np.fft.fft2(white)
    freq = np.fft.fftfreq(n) * n
    kx, ky = np.meshgrid(freq, freq)
    k = np.hypot(kx, ky)
    with np.errstate(divide="ignore", invalid="ignore"):
        high = 1.0 - np.exp(-0.5 * (k / max(k_lo, 1e-6)) ** 2)
        low = np.exp(-0.5 * (k / max(k_hi, 1e-6)) ** 2)
        radial = np.where(k > 0.0, k ** (-slope), 0.0)
    filt = high * low * radial
    h = np.fft.ifft2(spec * filt).real
    h -= h.mean()
    s = float(h.std())
    return h / s if s > 1e-12 else h


def make_height(kind: str, n: int, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    if kind == "vehicle_gentle":
        # Broad, pillow-soft panel waviness only: no fine grain, no sharp speckle.
        return (0.70 * band_field(n, rng, 1.0, 3.0, 0.55)
                + 0.30 * band_field(n, rng, 3.0, 7.0, 0.35))
    if kind == "concrete":
        # Uniform cast concrete: gentle trowel undulation + even fine grain.
        return (0.32 * band_field(n, rng, 1.2, 6.0, 0.60)
                + 0.48 * band_field(n, rng, 6.0, 24.0, 0.20)
                + 0.20 * band_field(n, rng, 20.0, 58.0, 0.08))
    if kind == "concrete_rough":
        # Uniform rough concrete: even aggregate bumps + deeper fine grit everywhere.
        return (0.30 * band_field(n, rng, 1.5, 7.0, 0.55)
                + 0.48 * band_field(n, rng, 5.0, 22.0, 0.18)
                + 0.22 * band_field(n, rng, 18.0, 66.0, 0.06))
    raise ValueError(f"unknown normal profile: {kind}")


def height_to_normal(height: np.ndarray, max_tilt_deg: float,
                     clip_percentile: float = 99.2) -> np.ndarray:
    """Convert a periodic height field to an OpenGL tangent-space normal map."""
    gx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    gy_img = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    grad_mag = np.hypot(gx, gy_img)
    p = float(np.percentile(grad_mag, clip_percentile))
    gain = math.tan(math.radians(max_tilt_deg)) / max(p, 1e-6)
    # OpenGL +Y points up in UV space; image rows run down, hence ny = +dH/drow.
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


# Maps are stored at a high slope range so the 8-bit PNG keeps fine XY precision;
# SurfaceNormalManager rescales them in half-float at runtime to the gentle final
# strength (normal_scale), avoiding visible 8-bit contour banding on smooth paint.
PROFILES = {
    # name: (seed, max tilt in degrees)
    "vehicle_gentle": (4127, 18.0),
    "concrete": (5209, 34.0),
    "concrete_rough": (6311, 52.0),
}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="assets/textures/normals")
    parser.add_argument("--size", type=int, default=512)
    args = parser.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, (seed, max_tilt) in PROFILES.items():
        h = make_height(name, args.size, seed)
        rgb = height_to_normal(h, max_tilt)
        img = Image.fromarray(np.round(rgb * 255.0).astype(np.uint8), "RGB")
        path = out_dir / f"{name}_nor_gl.png"
        img.save(path, optimize=True)
        xy = np.hypot(rgb[..., 0] * 2.0 - 1.0, rgb[..., 1] * 2.0 - 1.0)
        tilt = np.degrees(np.arctan(xy))
        # 8x8 block mean-tilt spread: a small ratio confirms spatially uniform density.
        bs = args.size // 8
        blocks = tilt.reshape(8, bs, 8, bs).mean(axis=(1, 3))
        print(f"{path}: {args.size}x{args.size}, mean tilt {tilt.mean():.2f} deg, "
              f"p95 {np.percentile(tilt, 95):.2f} deg, max {tilt.max():.2f} deg, "
              f"block mean-tilt {blocks.mean():.2f}+-{blocks.std():.2f}")


if __name__ == "__main__":
    main()
