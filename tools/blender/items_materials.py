"""Procedural materials and drawn labels for the loot-item kit (kit_items.py).

Node materials: fn(nb, r, size) -> colour socket (r = 0 clean / 1 rusted, size = metres the
cell covers). Drawn sheets: fn(r, px) -> float sRGB array (px, px, 3).

Items are seen at the game's fixed texel size (80 texels per metre by default), so a can
label is about 20 x 10 texels: labels are bold blocks of colour, never fine print."""
import math

import numpy as np

import bunker_materials as BM
import derelict_materials as D
from bunker_materials import grime, painted_metal
from derelict_materials import _hex, _rust


# =========================================================================== node materials

def _solid(nb, size, lo, hi, scale=3.0, seed=0.0):
    vec, w = nb.torus(*size)
    n, _ = nb.noise(*nb.offset(vec, w, seed), scale, detail=3.0)
    return vec, w, nb.ramp(n, [(0.3, lo), (0.7, hi)])


def _glass(nb, r, size, lo, hi, seed):
    """Glass: a dark body with bright vertical streaks (fake reflections) and dust."""
    vec, w, col = _solid(nb, size, lo, hi, 2.0, seed)
    sv, sw = nb.torus(*size, stretch=(1.0, 0.08))
    st, _ = nb.noise(*nb.offset(sv, sw, seed + 1.0), 6.0, detail=2.0)
    col = nb.mix(nb.mul(nb.smooth(0.62, 0.7, st), 0.55), col, "#d8dcd2")
    return grime(nb, vec, w, col, 0.12 + 0.25 * r, colour="#5a5240")


def glass_green(nb, r, size):
    return _glass(nb, r, size, "#1d3a24", "#2b5232", 1.0)


def glass_brown(nb, r, size):
    return _glass(nb, r, size, "#3e2210", "#5a3416", 2.0)


def glass_clear(nb, r, size):
    return _glass(nb, r, size, "#8d9a92", "#a9b5ad", 3.0)


def brass(nb, r, size):
    vec, w, col = _solid(nb, size, "#8a6d2c", "#b08f42", 5.0, 4.0)
    tar, _ = nb.noise(*nb.offset(vec, w, 5.0), 3.0, detail=5.0)
    col = nb.mix(nb.smooth(0.55 - 0.1 * r, 0.7, tar), col, "#4f4a2c")
    return col


def copper(nb, r, size):
    """Copper wire winding: tight bands round the spool, green-brown tarnish."""
    vec, w, col = _solid(nb, size, "#8c4a26", "#b0653a", 4.0, 6.0)
    col = nb.mix(nb.mul(nb.stripes(nb.v, 40, 0.25), 0.45), col, "#5a2d16")
    tar, _ = nb.noise(*nb.offset(vec, w, 7.0), 2.5, detail=4.0)
    return nb.mix(nb.smooth(0.6 - 0.12 * r, 0.75, tar), col, "#4e5a3c")


def rope(nb, r, size):
    """Three-strand rope: diagonal twists along v."""
    vec, w, col = _solid(nb, size, "#6e5a3a", "#8a7350", 6.0, 8.0)
    twist = nb.stripes(nb.add(nb.u, nb.mul(nb.v, 3.0)), 10, 0.3)
    col = nb.mix(nb.mul(twist, 0.6), col, "#3e3220")
    return grime(nb, vec, w, col, 0.2 + 0.3 * r, colour="#2d261b")


def wax(nb, r, size):
    vec, w, col = _solid(nb, size, "#c9c1a6", "#ddd6bd", 2.5, 9.0)
    drip, _ = nb.noise(*nb.offset(*nb.torus(*size, stretch=(1.0, 0.15)), 10.0), 5.0, detail=2.0)
    col = nb.mix(nb.mul(nb.smooth(0.58, 0.66, drip), 0.35), col, "#a79d80")
    return grime(nb, vec, w, col, 0.15 + 0.3 * r, colour="#4a4232")


def foil(nb, r, size):
    """Crinkled foil wrapper."""
    vec, w = nb.torus(*size)
    d, cell = nb.voronoi(vec, w, 9.0)
    col = nb.ramp(cell, [(0.0, "#6c6f6c"), (0.5, "#a3a6a1"), (1.0, "#cfd2cc")])
    return grime(nb, vec, w, col, 0.1 + 0.3 * r)


def tape(nb, r, size):
    """Silver duct tape: cloth weave showing through."""
    vec, w, col = _solid(nb, size, "#7e8386", "#979c9f", 4.0, 11.0)
    col = nb.mix(nb.mul(nb.stripes(nb.u, 30, 0.2), 0.18), col, "#5d6265")
    col = nb.mix(nb.mul(nb.stripes(nb.v, 30, 0.2), 0.12), col, "#5d6265")
    return grime(nb, vec, w, col, 0.15 + 0.3 * r)


def white_plastic(nb, r, size):
    vec, w, col = _solid(nb, size, "#bdb9ad", "#cfcbbf", 3.0, 12.0)
    return grime(nb, vec, w, col, 0.15 + 0.3 * r)


def black_plastic(nb, r, size):
    vec, w, col = _solid(nb, size, "#1c1c1b", "#2a2a28", 3.0, 13.0)
    return grime(nb, vec, w, col, 0.15 + 0.2 * r, colour="#4a4535")


def ceramic(nb, r, size):
    vec, w, col = _solid(nb, size, "#d2cfc4", "#e2dfd5", 2.0, 14.0)
    crack, _ = nb.noise(*nb.offset(vec, w, 15.0), 12.0, detail=2.0)
    line = nb.sub(1.0, nb.smooth(0.003, 0.01, nb.math("ABSOLUTE", nb.sub(crack, 0.5))))
    col = nb.mix(nb.mul(line, 0.4), col, "#7d776a")
    return grime(nb, vec, w, col, 0.1 + 0.3 * r)


def bakelite(nb, r, size):
    vec, w, col = _solid(nb, size, "#2a1a10", "#3d2717", 3.0, 16.0)
    return grime(nb, vec, w, col, 0.1 + 0.2 * r)


def cloth(nb, r, size):
    """Checked rag: faded red and cream gingham, stained."""
    vec, w = nb.torus(*size)
    a = nb.stripes(nb.u, 4, 0.5)     # 7.5 cm checks: big enough to survive the texel grid
    b = nb.stripes(nb.v, 4, 0.5)
    col = nb.mix(nb.mul(a, 0.5), "#c8bea4", "#8e3a2c")
    col = nb.mix(nb.mul(b, 0.5), col, "#8e3a2c")
    stain, _ = nb.noise(*nb.warp(*nb.offset(vec, w, 17.0), 0.2, 2.0), 1.6, detail=4.0)
    col = nb.mix(nb.remap(stain, 0.5 - 0.1 * r, 0.75, 0.0, 0.5), col, "#5a4630")
    return grime(nb, vec, w, col, 0.2 + 0.3 * r, colour="#3c3528")


def fruit(nb, r, size):
    """Preserved fruit seen through jar glass: dark orange-red with pale seeds."""
    vec, w = nb.torus(*size)
    d, cell = nb.voronoi(vec, w, 8.0)
    col = nb.ramp(cell, [(0.0, "#5e1e10"), (0.6, "#8a3315"), (1.0, "#a8501e")])
    seeds, _ = nb.noise(*nb.offset(vec, w, 18.0), 30.0, detail=1.0)
    col = nb.mix(nb.smooth(0.72, 0.76, seeds), col, "#d6b46a")
    return nb.mix(0.25, col, "#2b3a2a")


def olive_drab(nb, r, size):
    return painted_metal(nb, size, "#4b4e2f", "#575a37", chips=0.6, rust=0.5, seed=19.0, r=r)


def blue_plastic(nb, r, size):
    vec, w, col = _solid(nb, size, "#2e4a78", "#3a5a8c", 3.0, 20.0)
    return grime(nb, vec, w, col, 0.15 + 0.3 * r)


def matte_rubber(nb, r, size):
    vec, w, col = _solid(nb, size, "#2a2d27", "#363a32", 12.0, 21.0)
    return grime(nb, vec, w, col, 0.2 + 0.25 * r, colour="#4a4535")


# Pass-throughs to the existing kits' materials, so this kit's atlas can hold them too.
tin, plastic, enamel, linen, paper, cardboard = D.tin, D.plastic, D.enamel, D.linen, D.paper, D.cardboard
gunmetal, armory, canvas = D.gunmetal, D.armory, D.canvas
red, yellow, steel, rubber, wood, olive = BM.red, BM.yellow, BM.steel, BM.rubber, BM.wood, BM.olive


# =========================================================================== drawn labels

def _canvas(px, colour):
    yy, xx = np.mgrid[0:px, 0:px].astype(np.float32) / (px - 1)
    return np.tile(_hex(colour), (px, px, 1)), xx, yy


def _box(img, xx, yy, x0, y0, x1, y1, colour):
    img[(xx >= x0) & (xx <= x1) & (yy >= y0) & (yy <= y1)] = _hex(colour)


def _disc(img, xx, yy, cx, cy, rad, colour):
    img[(xx - cx) ** 2 + (yy - cy) ** 2 <= rad * rad] = _hex(colour)


def _cross(img, xx, yy, cx, cy, s, t, colour):
    _box(img, xx, yy, cx - t, cy - s, cx + t, cy + s, colour)
    _box(img, xx, yy, cx - s, cy - t, cx + s, cy + t, colour)


def _done(img, r, px, seed):
    return _rust(img, r, px, seed)


def lbl_medcross(r, px):
    img, xx, yy = _canvas(px, "#1d6b3c")
    _cross(img, xx, yy, 0.5, 0.5, 0.33, 0.12, "#e9e6dc")
    return _done(img, r, px, 1)


def lbl_can(r, px):
    """Food can wrap: cream with a broad red band and a pale panel (u round, v down)."""
    img, xx, yy = _canvas(px, "#c9b98f")
    _box(img, xx, yy, 0, 0.28, 1, 0.72, "#8e2a1f")
    _box(img, xx, yy, 0.1, 0.4, 0.4, 0.6, "#e2d8bb")
    _box(img, xx, yy, 0.6, 0.4, 0.9, 0.6, "#e2d8bb")
    return _done(img, r, px, 2)


def lbl_battery(r, px):
    img, xx, yy = _canvas(px, "#1b1b1a")
    _box(img, xx, yy, 0, 0, 1, 0.25, "#a8742c")
    _box(img, xx, yy, 0.15, 0.48, 0.85, 0.58, "#d9d4c6")
    _box(img, xx, yy, 0.62, 0.3, 0.7, 0.42, "#d9d4c6")
    return _done(img, r, px, 3)


def lbl_filter(r, px):
    img, xx, yy = _canvas(px, "#4a4f35")
    _box(img, xx, yy, 0, 0.32, 1, 0.68, "#dcd6c2")
    _box(img, xx, yy, 0.15, 0.44, 0.85, 0.56, "#2b2e22")
    return _done(img, r, px, 4)


def _card(colour, seed):
    def fn(r, px):
        img, xx, yy = _canvas(px, colour)
        _box(img, xx, yy, 0, 0.12, 1, 0.26, "#1b1b1a")
        _box(img, xx, yy, 0.1, 0.44, 0.32, 0.68, "#c2a24a")
        _box(img, xx, yy, 0.42, 0.48, 0.9, 0.56, "#e7e2d6")
        _box(img, xx, yy, 0.42, 0.64, 0.75, 0.72, "#e7e2d6")
        return _done(img, r, px, seed)
    return fn


card_red, card_blue, card_green = _card("#a32a20", 5), _card("#2c4e9a", 6), _card("#2f7d3c", 7)


def logbook(r, px):
    img, xx, yy = _canvas(px, "#4a1f1a")
    _box(img, xx, yy, 0.2, 0.28, 0.8, 0.46, "#d8ceb0")
    _box(img, xx, yy, 0.28, 0.34, 0.72, 0.4, "#3a302a")
    _box(img, xx, yy, 0, 0, 0.08, 1, "#2c1310")
    return _done(img, r, px, 8)


def lbl_water(r, px):
    """Water bottle wrap: white with a blue band and a big drop."""
    img, xx, yy = _canvas(px, "#d5d8d2")
    _box(img, xx, yy, 0, 0.6, 1, 0.8, "#2f5e9a")
    for cx in (0.25, 0.75):
        _disc(img, xx, yy, cx, 0.38, 0.11, "#3b72b8")
        img[(np.abs(xx - cx) < (0.27 - yy) * 0.6) & (yy > 0.1) & (yy < 0.3)] = _hex("#3b72b8")
    return _done(img, r, px, 9)


def lbl_ration(r, px):
    """Ration bar wrapper (top face): olive drab, black stencil bars, yellow corner."""
    img, xx, yy = _canvas(px, "#555a34")
    for k in range(3):
        _box(img, xx, yy, 0.14, 0.22 + k * 0.2, 0.86 - k * 0.15, 0.3 + k * 0.2, "#1d1f14")
    _box(img, xx, yy, 0.78, 0.0, 1.0, 0.18, "#c8a434")
    return _done(img, r, px, 10)


def lbl_matches(r, px):
    """Matchbox top: red with a yellow sunburst disc and a black band."""
    img, xx, yy = _canvas(px, "#9b2a1c")
    _disc(img, xx, yy, 0.5, 0.45, 0.28, "#d8a52c")
    _disc(img, xx, yy, 0.5, 0.45, 0.12, "#e8dcc0")
    _box(img, xx, yy, 0, 0.82, 1, 0.94, "#161616")
    return _done(img, r, px, 11)


def lbl_iodine(r, px):
    """Iodine tablet box: white with a blue band and a red cross."""
    img, xx, yy = _canvas(px, "#d9d6cb")
    _box(img, xx, yy, 0, 0.62, 1, 0.84, "#2c4f8c")
    _cross(img, xx, yy, 0.5, 0.33, 0.2, 0.07, "#a52a20")
    return _done(img, r, px, 12)


def lbl_tablets(r, px):
    """Purification tablet tube wrap: blue with white wave bands."""
    img, xx, yy = _canvas(px, "#2d5c8f")
    wave = 0.5 + 0.08 * np.sin(xx * math.tau * 2)
    img[np.abs(yy - wave) < 0.07] = _hex("#e5e8e2")
    img[np.abs(yy - wave + 0.24) < 0.04] = _hex("#e5e8e2")
    return _done(img, r, px, 13)


def lbl_antiseptic(r, px):
    """Antiseptic bottle label: cream paper, red border bars, a dark plus."""
    img, xx, yy = _canvas(px, "#c9bd98")
    _box(img, xx, yy, 0, 0.1, 1, 0.2, "#8c2219")
    _box(img, xx, yy, 0, 0.8, 1, 0.9, "#8c2219")
    _cross(img, xx, yy, 0.5, 0.5, 0.17, 0.06, "#2b2620")
    return _done(img, r, px, 14)


def lbl_preserves(r, px):
    """Jar label: cream with a green band and a fruit-red circle."""
    img, xx, yy = _canvas(px, "#d3c9a8")
    _box(img, xx, yy, 0, 0.7, 1, 0.82, "#3e5c2e")
    for cx in (0.25, 0.75):
        _disc(img, xx, yy, cx, 0.42, 0.16, "#8a2a1a")
    return _done(img, r, px, 15)


def lbl_ammo(r, px):
    """Ammo can side: olive with a yellow stencil band."""
    img, xx, yy = _canvas(px, "#3f4530")
    _box(img, xx, yy, 0.08, 0.36, 0.92, 0.5, "#c9a43a")
    _box(img, xx, yy, 0.08, 0.58, 0.6, 0.66, "#c9a43a")
    return _done(img, r, px, 16)


def valve_glass(r, px):
    """A radio valve's glass seen with its insides: dark glass, grey anode plates, a
    silvered top (getter flash), u round, v down."""
    img, xx, yy = _canvas(px, "#3a4038")
    _box(img, xx, yy, 0, 0, 1, 0.22, "#a8aca6")
    for cx in (0.2, 0.7):
        _box(img, xx, yy, cx - 0.09, 0.38, cx + 0.09, 0.9, "#6b6f69")
        _box(img, xx, yy, cx - 0.02, 0.3, cx + 0.02, 0.95, "#8f938c")
    return _done(img, r, px, 17)


def lbl_scrubber(r, px):
    """Scrubber cartridge band: olive with a cream stripe and a fan mark."""
    img, xx, yy = _canvas(px, "#4b5236")
    _box(img, xx, yy, 0, 0.3, 1, 0.7, "#d6cfb3")
    dx, dy = (xx - 0.5) * 2.2, yy - 0.5
    rr = np.hypot(dx, dy)
    a = np.arctan2(dy, dx)
    img[((rr < 0.15) & (np.sin(a * 3) > 0.3)) | (rr < 0.03)] = _hex("#1d1f17")
    return _done(img, r, px, 21)


def lbl_purifier(r, px):
    """Purifier filter band: white with a blue drop."""
    img, xx, yy = _canvas(px, "#e2e0d6")
    _box(img, xx, yy, 0, 0, 1, 0.12, "#2c4e7a")
    _box(img, xx, yy, 0, 0.88, 1, 1, "#2c4e7a")
    d = ((xx - 0.5) * 2.0) ** 2 + ((yy - 0.6) / 0.6) ** 2 < 0.12 ** 2
    tri = (yy > 0.32) & (yy < 0.56) & (np.abs(xx - 0.5) * 2.0 < (yy - 0.32) * 0.6)
    img[d | tri] = _hex("#2a5c9a")
    return _done(img, r, px, 22)
