"""Bunker fixtures kit: the systems gauge panel (four analogue dials with warning lamps),
its needles and lamp lenses. Later stages add machinery panels and the CRT terminal here.

    python3 tools/blender/kit_fixtures.py            # atlas + pieces

Dials read without words: each face has an icon (fuel can, water drop, fan, battery), a
270 degree scale with a red low zone. Their faces get finer texels than the world (FINE),
because they have to be read.
"""
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bunker_materials as BM  # noqa: E402
import items_materials as IM  # noqa: E402
import kitlib  # noqa: E402
from derelict_materials import _hex, _rust  # noqa: E402
from kitlib import P, T, B  # noqa: E402

SCALE_FROM = -135.0   # degrees from 12 o'clock, clockwise: value 0
SCALE_TO = 135.0      # value 1


def _canvas(px, colour):
    yy, xx = np.mgrid[0:px, 0:px].astype(np.float32) / (px - 1)
    return np.tile(_hex(colour), (px, px, 1)), xx, yy


def _dial(icon):
    def fn(r, px):
        img, xx, yy = _canvas(px, "#121211")
        dx, dy = xx - 0.5, yy - 0.5
        rr = np.hypot(dx, dy)
        ang = np.degrees(np.arctan2(dx, -dy))          # 0 at 12, clockwise
        img[rr < 0.47] = _hex("#d9d2b8")
        on_arc = (ang >= SCALE_FROM) & (ang <= SCALE_TO)
        red = on_arc & (ang <= SCALE_FROM + 270 * 0.2) & (rr > 0.36) & (rr < 0.43)
        img[red] = _hex("#a8281c")
        for k in range(11):
            a = math.radians(SCALE_FROM + 27 * k)
            major = k % 5 == 0
            d = np.abs(dx * math.cos(a) + dy * math.sin(a))   # distance from the tick's line
            along = dx * math.sin(a) - dy * math.cos(a)
            tick = (d < (0.022 if major else 0.012)) & (along > (0.3 if major else 0.34)) & (along < 0.44)
            img[tick] = _hex("#151413")
        icon(img, xx, yy)
        img[(rr > 0.47) & (rr < 0.5)] = _hex("#5c5a52")
        return _rust(img, r * 0.3, px, 41)
    return fn


def _box(img, xx, yy, x0, y0, x1, y1, c):
    img[(xx >= x0) & (xx <= x1) & (yy >= y0) & (yy <= y1)] = _hex(c)


def icon_fuel(img, xx, yy):
    _box(img, xx, yy, 0.4, 0.62, 0.6, 0.86, "#1b1a18")
    _box(img, xx, yy, 0.55, 0.57, 0.62, 0.64, "#1b1a18")
    _box(img, xx, yy, 0.44, 0.66, 0.56, 0.71, "#d9d2b8")


def icon_water(img, xx, yy):
    d = ((xx - 0.5) ** 2 + (yy - 0.78) ** 2) < 0.08 ** 2
    tri = (yy > 0.58) & (yy < 0.78) & (np.abs(xx - 0.5) < (yy - 0.58) * 0.42)
    img[d | tri] = _hex("#1d3d6a")


def icon_air(img, xx, yy):
    dx, dy = xx - 0.5, yy - 0.74
    rr = np.hypot(dx, dy)
    a = np.arctan2(dy, dx)
    blade = (rr < 0.13) & (np.sin(a * 3) > 0.35)
    img[blade | (rr < 0.03)] = _hex("#1b1a18")


def icon_power(img, xx, yy):
    _box(img, xx, yy, 0.38, 0.66, 0.62, 0.84, "#1b1a18")
    _box(img, xx, yy, 0.62, 0.71, 0.66, 0.79, "#1b1a18")
    _box(img, xx, yy, 0.41, 0.69, 0.47, 0.81, "#c9a43a")


CELLS = {
    "panel":      (0, 0, (0.6, 0.6), "tile", True, BM.olive),
    "steel":      (1, 0, (0.3, 0.3), "tile", True, BM.steel),
    "black":      (2, 0, (0.3, 0.3), "tile", False, IM.black_plastic),
    "brass":      (3, 0, (0.3, 0.3), "tile", True, IM.brass),
    "red":        (4, 0, (0.3, 0.3), "tile", True, BM.red),
    "red_glass":  (5, 0, (0.3, 0.3), "tile", True, lambda nb, r, size: IM._glass(nb, r, size, "#5a0f0a", "#8a1a12", 7.0)),
    "dial_fuel":  (0, 1, (1.0, 1.0), "fill", False, None),
    "dial_water": (1, 1, (1.0, 1.0), "fill", False, None),
    "dial_air":   (2, 1, (1.0, 1.0), "fill", False, None),
    "dial_power": (3, 1, (1.0, 1.0), "fill", False, None),
}
DRAWN = {"dial_fuel": _dial(icon_fuel), "dial_water": _dial(icon_water), "dial_air": _dial(icon_air),
         "dial_power": _dial(icon_power)}
FINE = {"dial_fuel": 6.0, "dial_water": 6.0, "dial_air": 6.0, "dial_power": 6.0}
KIT = kitlib.Kit("fixtures", CELLS, drawn=DRAWN, grid=8, fine=FINE)

DIALS = ("dial_fuel", "dial_water", "dial_air", "dial_power")
PANEL_Y = 1.42
DIAL_R = 0.066
SPACING = 0.19


def disc_xy(p, c, r, sides, cell):
    """Flat disc facing +z, UVs planar (image top = +y)."""
    island = p.new_island()
    pts = [(c[0] + r * math.cos(math.tau * i / sides), c[1] + r * math.sin(math.tau * i / sides), c[2]) for i in range(sides)]
    vs = [p.bm.verts.new(B(q)) for q in pts]
    p._face(vs, [(q[0] - c[0], -(q[1] - c[1])) for q in pts], cell, island, (0, 0, 1))


def piece_gauge_panel():
    """Wall panel at eye height: four dials in a row, a warning lamp socket above each,
    a conduit up to the ceiling. Origin on the wall line like other wall items."""
    p = P(KIT, "gauge_panel", "wall_item")
    w, h, d = 0.86, 0.5, 0.035
    p.box((0, PANEL_Y, T + d / 2), (w, h, d), "panel", skip=("back",))
    p.box((0, PANEL_Y - h / 2 - 0.012, T + d / 2 + 0.004), (w + 0.02, 0.024, d + 0.008), "steel", skip=("back",))
    p.tube((0.36, PANEL_Y + h / 2, T + 0.02), (0.36, 3.0, T + 0.02), 0.014, 6, "steel")
    z0 = T + d
    for k, cell in enumerate(DIALS):
        x = (k - 1.5) * SPACING
        y = PANEL_Y - 0.04
        mark = p.mark()   # housing: lathed along +y, then turned to face out of the panel (+z)
        p.lathe([(0.0, 0.0), (DIAL_R + 0.012, 0.0), (DIAL_R + 0.012, 0.03), (DIAL_R + 0.004, 0.036),
                 (DIAL_R, 0.028)], 16, ["steel", "steel", "brass", "brass"], c=(0, 0, 0))
        p.xform_since(mark, lambda q, x=x, y=y: (x + q[0], y - q[2], z0 + q[1]))
        disc_xy(p, (x, y, z0 + 0.027), DIAL_R, 20, cell)
        p.anchors["dial_%d" % k] = (x, y, z0 + 0.031)
        ly = PANEL_Y + 0.17
        p.tube((x, ly, z0), (x, ly, z0 + 0.012), 0.026, 10, "black", caps=True)
        p.anchors["lamp_%d" % k] = (x, ly, z0 + 0.012)
    return p


def piece_gauge_needle():
    """Needle pointing +y from its pivot, lying in the dial plane (facing +z), with a hub."""
    p = P(KIT, "gauge_needle", "dynamic")
    L, wb, wt = 0.056, 0.0065, 0.0015
    pts = [(-wb / 2, -0.012, 0.0), (wb / 2, -0.012, 0.0), (wt / 2, L, 0.0), (-wt / 2, L, 0.0)]
    p.quad(pts[3], pts[2], pts[1], pts[0], "red", (0, 0, 1))
    p.quad(pts[2], pts[3], pts[0], pts[1], "red", (0, 0, -1))
    p.tube((0, 0, -0.001), (0, 0, 0.004), 0.0075, 10, "black", caps=True)
    return p


def piece_warn_lens():
    """Red warning lamp dome, base at the origin, facing +z."""
    p = P(KIT, "warn_lens", "dynamic")
    mark = p.mark()
    p.lathe([(0.0, 0.0), (0.021, 0.0), (0.021, 0.008), (0.017, 0.02), (0.009, 0.027), (0.0, 0.029)], 12, "red_glass")
    p.xform_since(mark, lambda q: (q[0], -q[2], q[1]))
    return p


PIECES = [piece_gauge_panel, piece_gauge_needle, piece_warn_lens]


if __name__ == "__main__":
    a = sys.argv[1:]
    if "--" in a:
        a = a[a.index("--") + 1:]
    KIT.main(a, PIECES)
