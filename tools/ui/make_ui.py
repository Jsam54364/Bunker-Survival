"""Menu and button art for the wasteland UI: riveted steel plates, a hazard stripe, the
title in stencilled paint. Drawn with numpy/PIL (no Blender needed).

    python3 tools/ui/make_ui.py        # writes assets/ui/*.png

The title uses Anton (SIL Open Font License, assets/fonts/), cut into a stencil.
"""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
OUT = os.path.join(ROOT, "assets", "ui")
FONT = os.path.join(ROOT, "assets", "fonts", "Anton-Regular.ttf")


def hexc(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)


def noise(h, w, cells, seed):
    rng = np.random.default_rng(seed)
    small = Image.fromarray((rng.random((cells, max(2, int(cells * w / h)))) * 255).astype(np.uint8), "L")
    return np.asarray(small.resize((w, h), Image.Resampling.BICUBIC), np.float32) / 255.0


def fbm(h, w, seed, octaves=4, base=4):
    out = np.zeros((h, w), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        out += noise(h, w, base * 2 ** o, seed + o) * amp
        tot += amp
        amp *= 0.5
    return out / tot


def save(img, name, alpha=None):
    rgb = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
    if alpha is not None:
        a = (np.clip(alpha, 0, 1) * 255 + 0.5).astype(np.uint8)
        Image.fromarray(np.dstack([rgb, a]), "RGBA").save(os.path.join(OUT, name))
    else:
        Image.fromarray(rgb, "RGB").save(os.path.join(OUT, name))
    print("ui ->", name)


def plate(w, h, base, seed, rivets=True, bevel=6, pressed=False):
    """Painted steel plate: chipped paint over rust, a bevelled edge, rivets in the
    corners, scratches; transparent rounded corners."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    n = fbm(h, w, seed)
    col = np.tile(hexc(base), (h, w, 1)) * (0.82 + 0.3 * n)[..., None]
    chips = fbm(h, w, seed + 20, base=8)
    edge = np.minimum(np.minimum(xx, w - 1 - xx), np.minimum(yy, h - 1 - yy))
    rust = np.clip((chips - 0.62) * 6, 0, 1) + np.clip((10 - edge) / 10, 0, 1) * np.clip((chips - 0.4) * 3, 0, 1)
    rust = np.clip(rust, 0, 1)
    rust_col = hexc("#5a3018") * (0.7 + 0.5 * fbm(h, w, seed + 40, base=16))[..., None]
    col = col * (1 - rust[..., None]) + rust_col * rust[..., None]
    rng = np.random.default_rng(seed)
    img = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    for i in range(8):
        x0, y0 = rng.uniform(0, w), rng.uniform(0, h)
        L = rng.uniform(10, 60)
        a = rng.uniform(-0.4, 0.4)
        c = int(rng.uniform(85, 125))
        d.line([(x0, y0), (x0 + L * np.cos(a), y0 + L * np.sin(a))], fill=(c, c - 10, c - 25), width=1)
    col = np.asarray(img, np.float32) / 255.0
    # bevel: lit top-left, shadowed bottom-right
    lit = np.clip((bevel - np.minimum(xx, yy)) / bevel, 0, 1)
    dark = np.clip((bevel - np.minimum(w - 1 - xx, h - 1 - yy)) / bevel, 0, 1)
    if pressed:
        lit, dark = dark, lit
    col = col * (1 + 0.35 * lit[..., None]) * (1 - 0.45 * dark[..., None])
    if rivets:
        for cx, cy in ((14, 14), (w - 15, 14), (14, h - 15), (w - 15, h - 15)):
            r2 = (xx - cx) ** 2 + (yy - cy) ** 2
            head = r2 < 5.5 ** 2
            col[head] = col[head] * 0.6 + hexc("#8c8774") * 0.4
            hl = ((xx - cx + 1.5) ** 2 + (yy - cy + 1.5) ** 2) < 2.2 ** 2
            col[hl] = hexc("#c9c2a8")
            ring = (r2 >= 5.5 ** 2) & (r2 < 7.5 ** 2)
            col[ring] *= 0.55
            streak = (np.abs(xx - cx) < 2.5) & (yy > cy) & (yy < cy + 18 + 10 * rng.random())
            col[streak] = col[streak] * 0.7 + hexc("#5a3018") * 0.3
    if pressed:
        col = col * 0.8 + hexc("#c79a2a") * 0.12
    corner = 7.0
    cx = np.clip(np.maximum(corner - xx, xx - (w - 1 - corner)), 0, None)
    cy = np.clip(np.maximum(corner - yy, yy - (h - 1 - corner)), 0, None)
    alpha = np.clip(corner + 0.5 - np.hypot(cx, cy), 0, 1)
    return col, alpha


def hazard(w, h, seed):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    band = ((xx + yy) / 28.0) % 2.0 < 1.0
    col = np.where(band[..., None], hexc("#c89b1e"), hexc("#151412"))
    n = fbm(h, w, seed, base=6)
    wear = np.clip((n - 0.58) * 5, 0, 1)
    col = col * (1 - wear[..., None]) + hexc("#5a5246") * wear[..., None]
    return col * (0.85 + 0.2 * fbm(h, w, seed + 3, base=12))[..., None]


def title(text, size, seed):
    """Stencilled paint: letters with the stencil's bridges, sprayed edges, chipped."""
    font = ImageFont.truetype(FONT, size)
    l, t, r, b = font.getbbox(text)
    pad = 40
    w, h = r - l + pad * 2, b - t + pad * 2
    spacing = int(size * 0.06)
    w += spacing * (len(text) - 1)
    mask = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(mask)
    x = pad - l
    bridges = []
    for ch in text:
        cl, ct, cr, cb = font.getbbox(ch)
        d.text((x, pad - t), ch, font=font, fill=255)
        bridges.append(x + (cl + cr) * 0.5)
        x += font.getlength(ch) + spacing
    m = np.asarray(mask, np.float32) / 255.0
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    # stencil bridges: a horizontal gap through each letter's middle
    gap = np.abs(yy - h * 0.5) < size * 0.025
    m = m * (1 - gap)
    for bx in bridges:   # and a short vertical one in the closed letters' bowls
        m = m * (1 - ((np.abs(xx - bx) < size * 0.02) & (yy < h * 0.35) & (yy > h * 0.18)))
    soft = np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.2)), np.float32) / 255
    spray = np.random.default_rng(seed).random((h, w)) < soft * 0.35
    a = np.clip(m + spray * (1 - m) * 0.7, 0, 1)
    chips = np.clip((fbm(h, w, seed, base=10) - 0.66) * 6, 0, 1)
    a = a * (1 - chips)
    col = np.tile(hexc("#d6c79a"), (h, w, 1)) * (0.8 + 0.25 * fbm(h, w, seed + 5, base=6))[..., None]
    drip = (np.random.default_rng(seed + 9).random(w) < 0.012)
    for dx in np.nonzero(drip)[0]:
        col_on = m[:, dx] > 0.5
        if col_on.any():
            y0 = np.nonzero(col_on)[0].max()
            L = int(np.random.default_rng(int(dx)).uniform(8, 40))
            a[y0:y0 + L, max(dx - 1, 0):dx + 2] = np.maximum(a[y0:y0 + L, max(dx - 1, 0):dx + 2], 0.85)
    return col, a


def main():
    os.makedirs(OUT, exist_ok=True)
    col, a = plate(320, 112, "#3f452f", 1)
    save(col, "plate.png", a)
    col, a = plate(320, 112, "#2f3424", 2, pressed=True)
    save(col, "plate_down.png", a)
    col, a = plate(320, 112, "#5a4a1c", 3)
    save(col, "plate_hot.png", a)
    col, a = plate(512, 512, "#23261d", 4, bevel=10)
    save(col, "panel.png", a)
    save(hazard(512, 40, 5), "hazard.png")
    col, a = title("BUNKER", 260, 6)
    save(col, "title.png", a)


if __name__ == "__main__":
    main()
