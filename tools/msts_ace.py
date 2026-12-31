#!/usr/bin/env python3
"""Convert MSTS (Kuju/Simisa) binary or text .s shape files to glTF 2.0 (.glb).

Geometry, UVs, per-part matrices and texture references come from the shape
file itself (parsed with the `simisa` package, the same reader Open Rails uses).
Textures are MSTS .ace files, decoded following Open Rails' AceFile.cs.

Usage:
    python msts2glb.py <shape.s> [-o <outdir>] [--lod N] [--all-lods]
                       [--no-textures] [--scale S]

Each distance level (LOD) becomes its own .glb: <Name>.glb for the first level,
<Name>_LOD<k>.glb for the others.  Positions are baked from the MSTS part
matrices into shape space (Y up, Z along the car), normals renormalised,
triangles are de-duplicated per (point, normal, uv) triple.
"""
from __future__ import annotations

import argparse
import json
import os
import struct
import sys
import zlib
from pathlib import Path

import numpy as np

# ---------------------------------------------------------------- ace decoder

ACE_CH_MASK, ACE_CH_RED, ACE_CH_GREEN, ACE_CH_BLUE, ACE_CH_ALPHA = 2, 3, 4, 5, 6
OPTS_MIPMAPS, OPTS_RAW = 0x01, 0x10


def _unpack_ace(data: bytes) -> bytes:
    if data[:8] == b"SIMISA@F":
        if data[12:16] != b"@@@@":
            raise ValueError("bad compressed ace header")
        return zlib.decompress(data[18:], -15)
    if data[:8] == b"SIMISA@@":
        if data[16:24] != b"@@@@@@@@":
            raise ValueError("bad uncompressed ace header")
        return data[16:]
    raise ValueError("not an ace file")


def _dxt_decode(blocks: bytes, w: int, h: int, dxt: int, one_bit_alpha: bool = True) -> np.ndarray:
    """Decode DXT1/DXT3/DXT5 block data into HxWx4 uint8 RGBA."""
    bw, bh = max(1, (w + 3) // 4), max(1, (h + 3) // 4)
    block_size = {1: 8, 3: 16, 5: 16}[dxt]
    need = bw * bh * block_size
    buf = np.frombuffer(blocks[:need].ljust(need, b"\0"), dtype=np.uint8)
    out = np.zeros((bh * 4, bw * 4, 4), dtype=np.uint8)

    def rgb565(v):
        r = ((v >> 11) & 0x1F).astype(np.uint16)
        g = ((v >> 5) & 0x3F).astype(np.uint16)
        b = (v & 0x1F).astype(np.uint16)
        return np.stack([(r * 255 + 15) // 31, (g * 255 + 31) // 63,
                         (b * 255 + 15) // 31], axis=-1).astype(np.uint8)

    for by in range(bh):
        for bx in range(bw):
            off = (by * bw + bx) * block_size
            blk = buf[off:off + block_size]
            if dxt == 1:
                c = np.frombuffer(blk[0:4].tobytes(), dtype=np.uint16)
                idx_bits = np.frombuffer(blk[4:8].tobytes(), dtype=np.uint32)[0]
                alpha_zero = False
            elif dxt == 3:
                a = np.frombuffer(blk[0:8].tobytes(), dtype=np.uint16)
                c = np.frombuffer(blk[8:12].tobytes(), dtype=np.uint16)
                idx_bits = np.frombuffer(blk[12:16].tobytes(), dtype=np.uint32)[0]
                alpha_zero = False
            else:
                a0, a1 = blk[0], blk[1]
                bits = int.from_bytes(blk[2:8].tobytes(), "little")
                c = np.frombuffer(blk[8:12].tobytes(), dtype=np.uint16)
                idx_bits = np.frombuffer(blk[12:16].tobytes(), dtype=np.uint32)[0]
                alpha_zero = False

            col = np.zeros((4, 4), dtype=np.uint8)
            c0, c1 = rgb565(np.array([c[0], c[1]]))
            col[0, :3], col[1, :3] = c0, c1
            if dxt == 1 and c[0] <= c[1]:
                col[2, :3] = ((col[0, :3].astype(np.uint16) + col[1, :3]) // 2)
                col[3, :3] = 0
                alpha_zero = one_bit_alpha
            else:
                c0f = col[0, :3].astype(np.uint32)
                c1f = col[1, :3].astype(np.uint32)
                col[2, :3] = ((2 * c0f + c1f) // 3)
                col[3, :3] = ((c0f + 2 * c1f) // 3)

            if dxt == 1:
                if alpha_zero:
                    alphas = np.array([255, 255, 255, 0], dtype=np.uint8)
                else:
                    alphas = np.full(4, 255, dtype=np.uint8)
            elif dxt == 3:
                alphas = np.array([(a[0] & 0xF) * 17, (a[0] >> 12) * 17,
                                   (a[1] & 0xF) * 17, (a[1] >> 12) * 17,
                                   (a[2] & 0xF) * 17, (a[2] >> 12) * 17,
                                   (a[3] & 0xF) * 17, (a[3] >> 12) * 17], dtype=np.uint8)
            else:
                if a0 > a1:
                    alphas = np.array([a0, a1] + [
                        ((7 - i) * a0 + i * a1) // 7 for i in range(1, 7)], dtype=np.uint8)
                else:
                    alphas = np.array([a0, a1] + [
                        ((5 - i) * a0 + i * a1) // 5 for i in range(1, 5)] + [0, 255],
                        dtype=np.uint8)

            for py in range(4):
                for px in range(4):
                    k = py * 4 + px
                    i = (idx_bits >> (2 * k)) & 0x3
                    out[by * 4 + py, bx * 4 + px, :3] = col[i, :3]
                    if dxt == 3:
                        out[by * 4 + py, bx * 4 + px, 3] = alphas[k]
                    elif dxt == 5:
                        ai = (bits >> (3 * k)) & 0x7
                        out[by * 4 + py, bx * 4 + px, 3] = alphas[ai]
                    else:
                        out[by * 4 + py, bx * 4 + px, 3] = alphas[i]
    return out[:h, :w]


def _raw_decode(buf: bytes, w: int, h: int, fmt: int,
                one_bit_alpha: bool = True) -> np.ndarray:
    """Decode the 'raw' (pre-converted) ace surface formats."""
    out = np.zeros((h, w, 4), dtype=np.uint8)
    if fmt == 0x12:
        return _dxt_decode(buf, w, h, 1, one_bit_alpha)
    if fmt == 0x14:
        return _dxt_decode(buf, w, h, 3)
    if fmt == 0x16:
        return _dxt_decode(buf, w, h, 5)
    if fmt == 0x0E:      # BGR565
        need = w * h * 2
        v = np.frombuffer(buf[:need].ljust(need, b"\0"), dtype="<u2").reshape(h, w)
        r = ((v >> 11) & 0x1F).astype(np.uint16)
        g = ((v >> 5) & 0x3F).astype(np.uint16)
        b = (v & 0x1F).astype(np.uint16)
        out[..., 0] = (r * 255 + 15) // 31
        out[..., 1] = (g * 255 + 31) // 63
        out[..., 2] = (b * 255 + 15) // 31
        out[..., 3] = 255
        return out
    if fmt == 0x10:      # BGRA5551
        need = w * h * 2
        v = np.frombuffer(buf[:need].ljust(need, b"\0"), dtype="<u2").reshape(h, w)
        out[..., 0] = ((v >> 10) & 0x1F).astype(np.uint16) * 255 // 31
        out[..., 1] = ((v >> 5) & 0x1F).astype(np.uint16) * 255 // 31
        out[..., 2] = (v & 0x1F).astype(np.uint16) * 255 // 31
        out[..., 3] = np.where((v >> 15) & 1, 255, 0)
        return out
    if fmt == 0x11:      # BGRA4444
        need = w * h * 2
        v = np.frombuffer(buf[:need].ljust(need, b"\0"), dtype="<u2").reshape(h, w)
        out[..., 0] = ((v >> 8) & 0xF).astype(np.uint16) * 17
        out[..., 1] = ((v >> 4) & 0xF).astype(np.uint16) * 17
        out[..., 2] = (v & 0xF).astype(np.uint16) * 17
        out[..., 3] = ((v >> 12) & 0xF).astype(np.uint16) * 17
        return out
    raise ValueError(f"unsupported ace surface format 0x{fmt:02X}")


def load_ace(path: str | Path) -> np.ndarray:
    """Decode an MSTS .ace texture into an HxWx4 uint8 RGBA array."""
    data = _unpack_ace(Path(path).read_bytes())
    pos = 0

    def take(n):
        nonlocal pos
        chunk = data[pos:pos + n]
        pos += n
        return chunk

    if take(4) != b"\x01\x00\x00\x00":
        raise ValueError("bad ace body signature")
    options, width, height, surface_format, channel_count = struct.unpack("<5i", take(20))
    take(128)
    channels = []
    for _ in range(channel_count):
        size, chtype = struct.unpack("<QQ", take(16))
        channels.append((size, chtype))
    mipmaps = bool(options & OPTS_MIPMAPS)
    image_count = 1 + (int(np.log2(width)) if mipmaps else 0)

    if options & OPTS_RAW:
        # MSTS stores 1-bit alpha inside DXT1; when the ace declares a separate
        # mask/alpha channel the DXT colour data is meant to be opaque.
        one_bit_alpha = not any(t in (ACE_CH_MASK, ACE_CH_ALPHA) for _, t in channels)
        take(image_count * 4)                     # mipmap offset table
        buf = b""
        for i in range(image_count):
            w, h = width >> i, height >> i
            if w >= 4 and h >= 4:
                (length,) = struct.unpack("<i", take(4))
                buf = take(length)
            if i == 0:
                return _raw_decode(buf, w, h, surface_format, one_bit_alpha)
        raise ValueError("no mip 0")

    # structured (bit-plane) data: per-scanline offset tables first
    for i in range(image_count):
        take(4 * (height >> i))
    img = np.zeros((height, width, 4), dtype=np.uint8)
    img[..., 3] = 255
    planes: dict[int, bytes] = {}
    for i in range(image_count):
        w, h = width >> i, height >> i
        for y in range(h):
            for size, chtype in channels:
                if size == 1:
                    n = (w + 7) // 8
                    raw = take(n)
                    vals = bytearray(w)
                    for x in range(w):
                        vals[x] = ((raw[x // 8] >> (7 - (x % 8))) & 1) * 255
                    planes[chtype] = bytes(vals)
                else:
                    planes[chtype] = take(w)
            if i == 0:
                row = img[y]
                for src, dst in ((ACE_CH_RED, 0), (ACE_CH_GREEN, 1), (ACE_CH_BLUE, 2)):
                    if src in planes:
                        row[:, dst] = np.frombuffer(planes[src], dtype=np.uint8)[:w]
                if ACE_CH_ALPHA in planes:
                    row[:, 3] = np.frombuffer(planes[ACE_CH_ALPHA], dtype=np.uint8)[:w]
                elif ACE_CH_MASK in planes:
                    row[:, 3] = np.frombuffer(planes[ACE_CH_MASK], dtype=np.uint8)[:w]
    return img


def encode_png(rgba) -> bytes:
    """Encode an HxWx4 uint8 array as PNG bytes (RGBA8, no filtering)."""
    h, w = rgba.shape[:2]
    raw = b"".join(b"\x00" + rgba[y].tobytes() for y in range(h))

    def chunk(tag, payload):
        return (struct.pack(">I", len(payload)) + tag + payload
                + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF))

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b""))


def write_png(path, rgba) -> None:
    Path(path).write_bytes(encode_png(rgba))
