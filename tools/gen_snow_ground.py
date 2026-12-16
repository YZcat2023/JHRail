# -*- coding: utf-8 -*-
"""生成写实积雪地表反照率：以 Poly Haven forrest_ground_01 的地表细节为底，
映射为冷灰白积雪 + 轻微风蚀斑驳。输出 assets/textures/terrain/snow_ground_Diffuse_2k.jpg"""
import os
import numpy as np
from PIL import Image, ImageFilter

root = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "textures", "terrain")
src = Image.open(os.path.join(root, "forrest_ground_01_Diffuse_2k.jpg")).convert("RGB").resize((1024, 1024), Image.LANCZOS)
a = np.asarray(src).astype(np.float32) / 255.0
lum = (0.299 * a[..., 0] + 0.587 * a[..., 1] + 0.114 * a[..., 2]).astype(np.float32)
# 细节高频：保留原林地的微起伏与雪面凹凸
low_img = Image.fromarray(np.clip(lum * 255.0, 0, 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(18))
low = np.asarray(low_img).astype(np.float32) / 255.0
detail = np.clip((lum - low) * 1.5, -0.18, 0.18)

# 低频风蚀/雪堆斑驳：随机网格双三次放大
rng = np.random.default_rng(20261215)
grid = rng.normal(0.0, 1.0, (24, 24)).astype(np.float32)
g = Image.fromarray(np.uint8(np.clip(grid * 36.0 + 128.0, 0, 255)), "L").resize((1024, 1024), Image.BICUBIC)
g2 = Image.fromarray(np.uint8(np.clip(rng.normal(0.0, 1.0, (96, 96)) * 36.0 + 128.0, 0, 255)), "L").resize((1024, 1024), Image.BICUBIC)
macro = (np.asarray(g).astype(np.float32) - 128.0) / 36.0 * 0.055 + (np.asarray(g2).astype(np.float32) - 128.0) / 36.0 * 0.025

# 雪的白不是纯白：受天光影响的冷灰白；暗处透出一点地表土色
base = np.array([0.80, 0.835, 0.885], np.float32)
val = (0.93 + macro + detail * 0.65)[..., None]
c = base[None, None, :] * val
# 极低洼处略带冷蓝，风蚀薄处透出微弱灰褐
c *= np.array([0.99, 1.0, 1.035], np.float32)[None, None, :]
thin = np.clip((-macro - 0.015) * 10.0, 0.0, 1.0)[..., None] * 0.16
c = c * (1.0 - thin) + np.array([0.52, 0.52, 0.50], np.float32)[None, None, :] * thin
c = np.clip(c, 0.0, 1.0)
out = Image.fromarray((c * 255.0 + 0.5).astype(np.uint8), "RGB")
out_path = os.path.join(root, "snow_ground_Diffuse_2k.jpg")
out.save(out_path, quality=93)
arr = np.asarray(out).astype(np.float32) / 255.0
print("snow_ground_Diffuse_2k.jpg", out.size, "mean", np.round(arr.mean((0, 1)), 3), "p10/p90", np.round(np.percentile(arr, (10, 90), axis=(0, 1)), 3))
