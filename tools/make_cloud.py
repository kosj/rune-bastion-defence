"""Soft cumulus sprites for the title sky (assets/textures/title_clouds.png).

    python3 tools/make_cloud.py

Four clouds side by side in one 1024x256 texture (the title picks one by UV): a heap of soft round
puffs with a flatter underside, white on top and shaded toward the base. Alpha only fades at the
edges, so the title tints them with the evening light."""
import math
import random
import numpy as np
from PIL import Image

W, H, N = 256, 256, 4
out = np.zeros((H, W * N, 4), np.float32)
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
def noise(rnd, h, w, scale):
    g = np.array([[rnd.random() for _ in range(w // scale + 2)] for _ in range(h // scale + 2)], np.float32)
    img = Image.fromarray((g * 255).astype(np.uint8)).resize((w + 2 * scale, h + 2 * scale), Image.BICUBIC)
    return np.asarray(img, np.float32)[scale:scale + h, scale:scale + w] / 255.0


for c in range(N):
    rnd = random.Random(11 + c * 7)
    dens = np.zeros((H, W), np.float32)
    base = H * 0.68
    span = 0.24 + 0.08 * rnd.random()
    for i in range(26):
        # puffs crowd the middle and grow toward it, so the heap has one outline and a dome
        u = (rnd.random() * 2.0 - 1.0) * span
        cx = W * (0.5 + u)
        r = W * (0.07 + 0.08 * rnd.random()) * (1.0 - abs(u) / span * 0.45)
        cy = base - r * (0.2 + 0.9 * rnd.random()) * (1.3 - abs(u) / span)
        d = np.sqrt((xx - cx) ** 2 + ((yy - cy) * 1.1) ** 2) / r
        dens += np.clip(1.0 - d, 0, 1) ** 1.5
    n = 0.6 * noise(rnd, H, W, 16) + 0.4 * noise(rnd, H, W, 6)
    dens = dens * (0.75 + 0.5 * n)
    under = np.clip((base + H * 0.05 - yy) / (H * 0.12), 0, 1)
    dens *= under
    a = np.clip((dens - 0.04) * 1.3, 0, 1)
    a = a * a * (3 - 2 * a)
    shade = np.clip((yy - (base - H * 0.30)) / (H * 0.34), 0, 1)
    col = np.stack([1.0 - 0.16 * shade, 1.0 - 0.21 * shade, 1.0 - 0.18 * shade], -1)
    out[:, c * W:(c + 1) * W, :3] = col
    out[:, c * W:(c + 1) * W, 3] = a * 0.92
img = Image.fromarray((out * 255).astype(np.uint8), "RGBA")
img.save("assets/textures/title_clouds.png", optimize=True)
print("wrote assets/textures/title_clouds.png", img.size)
