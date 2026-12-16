# -*- coding: utf-8 -*-
"""把 Poly Haven forrest_ground_01 的林地反照率调成写实温带草甸（保留枯枝/苔藓细节与明暗），
法线/ARM 沿用原贴图。输出 assets/textures/terrain/meadow_ground_Diffuse_2k.jpg"""
import os
import numpy as np
from PIL import Image
root = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "textures", "terrain")
src = Image.open(os.path.join(root, "forrest_ground_01_Diffuse_2k.jpg")).convert("RGB").resize((1024, 1024), Image.LANCZOS)
a = np.asarray(src).astype(np.float32) / 255.0
r, g, b = a[..., 0], a[..., 1], a[..., 2]
lum = 0.299 * r + 0.587 * g + 0.114 * b
lum = (lum - lum.mean()) / max(lum.std(), 1e-4) * 0.085 + 0.44   # 归一化明暗到草甸曝光
t = np.clip((lum - 0.20) / 0.50, 0.0, 1.0)[..., None]

def lerp(a, b, k):
    return a * (1.0 - k) + b * k

dark = np.array([0.070, 0.110, 0.045], np.float32)
mid = np.array([0.165, 0.235, 0.090], np.float32)
light = np.array([0.335, 0.375, 0.180], np.float32)
lo = lerp(dark, mid, np.clip(t * 2.0, 0, 1))
hi = lerp(mid, light, np.clip((t - 0.5) * 2.0, 0, 1))
c = np.where(t < 0.5, lo, hi)

# 原图枯叶/土的比例 → 局部偏黄绿（干草/枯枝感）；原图苔绿色比例 → 更深绿
warm = np.clip((r - g) * 3.2, 0.0, 1.0)[..., None]
lush = np.clip((g - r) * 5.0, 0.0, 1.0)[..., None]
dry = np.array([0.385, 0.350, 0.205], np.float32)
deep = np.array([0.108, 0.190, 0.060], np.float32)
c = lerp(c, dry, warm * 0.42)
c = lerp(c, deep, lush * 0.40)
# 加回原图高频细节（避免糊成色块）
detail = (a - a.mean(axis=(0, 1), keepdims=True))
c = c + detail * 0.55
out = Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8), "RGB")
out.save(os.path.join(root, "meadow_ground_Diffuse_2k.jpg"), quality=94)
print("meadow_ground_Diffuse_2k.jpg", out.size)
