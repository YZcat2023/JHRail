"""Offline tangent normals and cutout for the AC coach. No runtime baking."""
import io
import numpy as np
from PIL import Image


def bake(g, buf):
    g.update(images=[], textures=[])

    def texture(label, pixels):
        stream = io.BytesIO()
        Image.fromarray(np.uint8(np.clip(pixels, 0, 255))).save(stream, "PNG")
        payload = stream.getvalue()
        idx = len(g["images"])
        g["images"].append(dict(name=label, mimeType="image/png", bufferView=len(g["bufferViews"])))
        g["textures"].append(dict(source=idx))
        g["bufferViews"].append(dict(buffer=0, byteOffset=len(buf), byteLength=len(payload)))
        buf.extend(payload)
        buf.extend(bytes(-len(buf) % 4))
        return dict(index=idx)

    def normal(label, height, width_m, height_m):
        # UV v grows down the PNG; glTF normal map green is positive upward.
        dv, du = np.gradient(height, height_m / len(height), width_m / height.shape[1])
        n = np.stack([-du, dv, np.ones_like(du)], axis=-1)
        n /= np.linalg.norm(n, axis=-1, keepdims=True)
        return texture(label, 127.5 * (n + 1))

    v, u = (np.indices((256, 128)) + .5) / np.array([256, 128])[:, None, None]
    h = (.009 + .004*v) * np.sin(8*np.pi*u + .27*np.sin(3*v) + .25*v)
    folds = normal("YZ22B_folds", h, .178, .921)
    for m in [18, 19]:
        g["materials"][m]["normalTexture"] = folds

    y, x = ((np.indices((256, 256)) + .5) / 256 - .5) * .5
    r = np.hypot(x, y)
    wire = np.minimum(abs(x), abs(y))
    for radius in [.061, .103, .138, .147, .191, .202, .218, .236, .245]:
        wire = np.minimum(wire, abs(r-radius))
    h = np.sqrt(np.maximum(0, .0032**2 - wire**2))
    cover = (r < .248) & (wire < .0032)
    rgba = np.full((*r.shape, 4), 255, dtype=np.uint8)
    rgba[:, :, 3] = 255 * cover
    guard = g["materials"][30]
    guard.update(alphaMode="MASK", alphaCutoff=.4,
                 normalTexture=normal("YZ22B_guard_relief", h, .5, .5))
    guard["pbrMetallicRoughness"]["baseColorTexture"] = texture("YZ22B_guard_cutout", rgba)
