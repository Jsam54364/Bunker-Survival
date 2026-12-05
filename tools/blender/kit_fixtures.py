"""Bunker fixtures kit: the systems gauge panel (four analogue dials with warning lamps),
its needles and lamp lenses; the moving parts of the home machinery (the generator's
pull-start handle, fuel cap and fan; the air scrubber with its fan and cartridge hatch;
the water purifier with its filter canister, tap and basin; toggle switches and status
lamps); and the derelicts' hazards (a leaking radioactive drum, torn sheet metal).
Later stages add the CRT terminal here.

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
from kitlib import P, T, B, H as H_CEIL, vadd, vmul  # noqa: E402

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


def pleat(r, px):
    """Filter media: cream pleats with dust settled in the folds."""
    img, xx, yy = _canvas(px, "#cfc6a6")
    folds = np.abs(np.sin(xx * math.pi * 12))
    img *= (0.62 + 0.38 * folds)[..., None]
    img = img * (1 - 0.25 * yy[..., None]) + _hex("#6b5b3e") * 0.25 * yy[..., None]
    return _rust(img, r * 0.4, px, 52)


def water(r, px):
    img, xx, yy = _canvas(px, "#5f7780")
    streak = 0.5 + 0.5 * np.sin(xx * math.pi * 6 + np.sin(yy * 9) * 0.6)
    img = img * (0.8 + 0.35 * streak)[..., None]
    return np.clip(img, 0, 1)


def rad_label(r, px):
    """Radiation sticker: the three-blade sign, magenta on yellow, scuffed."""
    img, xx, yy = _canvas(px, "#c9a632")
    dx, dy = xx - 0.5, yy - 0.5
    rr = np.hypot(dx, dy)
    ang = np.degrees(np.arctan2(dx, -dy)) % 360
    blades = ((ang % 120) < 60) & (rr > 0.1) & (rr < 0.36)
    img[blades | (rr < 0.065)] = _hex("#6d1e57")
    img[(rr > 0.44)] = _hex("#2a2620")
    return _rust(img, 0.25 + r * 0.4, px, 61)


def drum_paint(r, px):
    """A waste drum's grey-green paint gone to rust, with corrosion running from a seam."""
    img, xx, yy = _canvas(px, "#55604a")
    rng = np.random.default_rng(7)
    small = rng.random((16, 16))
    from PIL import Image
    n = np.asarray(Image.fromarray((small * 255).astype(np.uint8)).resize((px, px), Image.Resampling.BICUBIC), np.float32) / 255
    img = img * (0.8 + 0.3 * n)[..., None]
    run = np.exp(-((xx - 0.62) / 0.05) ** 2) * (yy > 0.2)
    img = img * (1 - 0.6 * run[..., None]) + _hex("#6b3a1c") * 0.6 * run[..., None]
    return _rust(img, 0.5 + r * 0.5, px, 67)


def mirror(r, px):
    """Old mirror: grey-blue with a pale streak, foxed spots creeping in from the edge."""
    img, xx, yy = _canvas(px, "#5d676b")
    streak = np.exp(-((xx + yy * 0.6 - 0.7) / 0.08) ** 2)
    img = img + streak[..., None] * 0.28
    edge = np.minimum(np.minimum(xx, 1 - xx), np.minimum(yy, 1 - yy))
    rng = np.random.default_rng(3)
    spots = rng.random((px, px)) < 0.004 * np.exp(-edge * 12)[..., None].squeeze()
    img[spots] = _hex("#2e2a22")
    img = img * (1 - 0.35 * np.exp(-edge * 18))[..., None]
    return np.clip(img, 0, 1)


def tarp(r, px):
    """Olive tarpaulin: woven, creased, dusty."""
    img, xx, yy = _canvas(px, "#4a4d33")
    weave = 0.5 + 0.5 * np.sin(xx * math.tau * 40) * np.sin(yy * math.tau * 40)
    img = img * (0.9 + 0.12 * weave)[..., None]
    crease = np.abs(np.sin((xx * 3 + yy * 1.3) * math.tau * 0.5))
    img = img * (0.78 + 0.22 * crease)[..., None]
    dust = np.clip(1.0 - yy * 1.4, 0, 1)
    img = img * (1 - 0.25 * dust[..., None]) + _hex("#7a7358") * 0.25 * dust[..., None]
    return _rust(np.clip(img, 0, 1), 0.2 + r * 0.3, px, 81)


def corrugated(r, px):
    """Corrugated steel shutter: ribs, paint worn to rust."""
    img, xx, yy = _canvas(px, "#5c5f52")
    rib = 0.5 + 0.5 * np.cos(yy * math.tau * 10)
    img = img * (0.62 + 0.45 * rib)[..., None]
    return _rust(np.clip(img, 0, 1), 0.55 + r * 0.4, px, 83)


def dirt(r, px):
    """Packed earth and sand that has pushed in under the shutter."""
    img, xx, yy = _canvas(px, "#5e4f38")
    rng = np.random.default_rng(11)
    n = rng.random((px, px))
    img = img * (0.8 + 0.35 * n)[..., None]
    pebbles = rng.random((px, px)) > 0.985
    img[pebbles] = _hex("#8a806a")
    return np.clip(img, 0, 1)


def curtain(r, px):
    """Shower curtain: grubby off-white plastic with faded stripes and mildew at the hem."""
    img, xx, yy = _canvas(px, "#b9b6a6")
    stripes = (np.sin(xx * math.tau * 5) > 0.6)
    img[stripes] = img[stripes] * 0.82
    mold = np.clip((yy - 0.75) * 4, 0, 1)
    img = img * (1 - 0.45 * mold[..., None]) + _hex("#3c4a2a") * 0.45 * mold[..., None]
    return np.clip(img, 0, 1)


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
    "yellow":     (6, 0, (0.4, 0.4), "tile", True, BM.yellow),
    "machine":    (7, 0, (1.0, 1.0), "tile", True, BM.machine),
    "rubber":     (4, 1, (0.4, 0.4), "tile", False, BM.rubber),
    "glass_green": (5, 1, (0.3, 0.3), "tile", True, lambda nb, r, size: IM._glass(nb, r, size, "#0f3a17", "#1b5a26", 8.0)),
    "glass_amber": (6, 1, (0.3, 0.3), "tile", True, lambda nb, r, size: IM._glass(nb, r, size, "#5a3a08", "#8a5a10", 9.0)),
    "glass_clear": (7, 1, (0.3, 0.3), "tile", True, IM.glass_clear),
    "ceramic":    (0, 2, (0.3, 0.3), "tile", False, IM.ceramic),
    "pleat":      (1, 2, (0.3, 0.3), "tile", False, None),
    "water":      (2, 2, (0.3, 0.3), "tile", True, None),
    "rad_label":  (3, 2, (1.0, 1.0), "fill", False, None),
    "drum":       (4, 2, (1.0, 1.0), "tile", True, None),
    "sheet":      (5, 2, (1.0, 1.0), "tile", True, BM.steel),
    "mirror":     (6, 2, (0.5, 0.6), "fill", True, None),
    "tarp":       (7, 2, (1.5, 1.5), "tile", False, None),
    "corrugated": (0, 3, (1.0, 1.0), "tile", True, None),
    "dirt":       (1, 3, (1.0, 1.0), "tile", False, None),
    "curtain":    (2, 3, (0.6, 0.6), "tile", False, None),
}
DRAWN = {"dial_fuel": _dial(icon_fuel), "dial_water": _dial(icon_water), "dial_air": _dial(icon_air),
         "dial_power": _dial(icon_power), "pleat": pleat, "water": water, "rad_label": rad_label,
         "drum": drum_paint, "mirror": mirror, "tarp": tarp, "corrugated": corrugated, "dirt": dirt,
         "curtain": curtain}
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


# =========================================================================== home machinery

def piece_gen_handle():
    """The generator's pull-start: a yellow T-grip on a short stem. Origin where the cord
    ties on; the grip lies along x just in front of it (+z)."""
    p = P(KIT, "gen_handle", "dynamic")
    p.tube((0, 0, 0), (0, 0, 0.028), 0.007, 6, "yellow", caps=True)
    p.tube((-0.06, 0, 0.034), (0.06, 0, 0.034), 0.015, 8, "yellow", caps=True)
    return p


def piece_gen_cord():
    """Starter cord: one metre along +z (the game stretches it)."""
    p = P(KIT, "gen_cord", "dynamic")
    p.tube((0, 0, 0), (0, 0, 1.0), 0.0035, 5, "rubber")
    return p


def piece_gen_cap():
    """Fuel filler cap, knurled, origin at its bottom."""
    p = P(KIT, "gen_cap", "dynamic")
    p.lathe([(0, 0), (0.042, 0), (0.044, 0.006), (0.044, 0.026), (0.036, 0.034), (0.012, 0.036), (0.012, 0.046),
             (0, 0.046)], 12, "yellow")
    return p


def piece_gen_fan():
    """Radiator fan: five pitched blades round a hub, spinning about x (faces -x)."""
    p = P(KIT, "gen_fan", "dynamic")
    p.tube((0.02, 0, 0), (-0.05, 0, 0), 0.05, 8, "machine", caps=True)
    for k in range(5):
        a = math.tau * k / 5
        u = (0.0, math.cos(a), math.sin(a))
        t = (0.0, -math.sin(a), math.cos(a))
        root, tip = vmul(u, 0.05), vmul(u, 0.27)
        tw = 0.05
        q = [vadd(vadd(root, vmul(t, tw)), (-0.02, 0, 0)), vadd(vadd(tip, vmul(t, tw * 1.6)), (-0.03, 0, 0)),
             vadd(vadd(tip, vmul(t, -tw * 1.6)), (0.01, 0, 0)), vadd(vadd(root, vmul(t, -tw)), (0.02, 0, 0))]
        p.quad(q[0], q[1], q[2], q[3], "machine", (-1, 0, 0))
        p.quad(q[3], q[2], q[1], q[0], "machine", (1, 0, 0))
    return p


def piece_toggle_base():
    """A machine switch's base plate (the lever is separate), facing +z."""
    p = P(KIT, "toggle_base", "dynamic")
    p.box((0, 0, 0.006), (0.075, 0.11, 0.012), "steel", skip=("back",))
    p.box((0, 0, 0.0135), (0.022, 0.06, 0.003), "black", skip=("back",))
    return p


def piece_toggle_lever():
    """Yellow toggle lever pointing +y from its pivot (rotates about x: up = on)."""
    p = P(KIT, "toggle_lever", "dynamic")
    p.tube((0, 0, 0), (0, 0.055, 0), 0.006, 6, "yellow", caps=True)
    p.tube((0, 0.05, 0), (0, 0.068, 0), 0.011, 8, "yellow", caps=True)
    return p


def _lamp(name, cell):
    def fn():
        p = P(KIT, name, "dynamic")
        mark = p.mark()
        p.lathe([(0.0, 0.0), (0.016, 0.0), (0.016, 0.006), (0.012, 0.016), (0.0, 0.02)], 10, cell)
        p.xform_since(mark, lambda q: (q[0], -q[2], q[1]))
        return p
    return fn


piece_lamp_green = _lamp("lamp_green", "glass_green")
piece_lamp_amber = _lamp("lamp_amber", "glass_amber")


SCRUB_Y = 1.95


def piece_scrubber():
    """The bunker's air scrubber, high on the wall: an intake behind a guard (the fan is
    separate), a hatch for the cartridge on the right (separate), a switch and a lamp
    under it, a duct up to the ceiling. Front at z = T + 0.35."""
    p = P(KIT, "scrubber", "wall_item")
    y, w, h, d = SCRUB_Y, 0.9, 0.7, 0.35
    f = T + d
    p.box((0, y, T + d / 2), (w, h, d), "machine", skip=("back",))
    fc = (-0.17, y, f)
    p.tube((fc[0], y, f - 0.06), (fc[0], y, f + 0.003), 0.225, 14, "black", double=True)
    p.ring((fc[0], y, f + 0.02), (0, 0, 1), 0.225, 0.012, 14, "steel", spokes=0)
    for k in range(5):
        yy = y - 0.16 + k * 0.08
        half = math.sqrt(max(0.225 ** 2 - (yy - y) ** 2, 0.0))
        p.tube((fc[0] - half, yy, f + 0.022), (fc[0] + half, yy, f + 0.022), 0.005, 4, "steel")
    p.anchors["fan"] = (fc[0], y, f - 0.03)
    # cartridge bay: a recess the hatch closes over
    p.box((0.27, y + 0.08, f - 0.002), (0.3, 0.38, 0.004), "black", skip=("back",))
    p.anchors["hatch"] = (0.12, y + 0.08, f + 0.002)
    p.anchors["switch"] = (0.18, y - 0.24, f)
    p.anchors["lamp"] = (0.36, y - 0.24, f)
    p.box((0, y + h / 2 + (H_CEIL - y - h / 2) / 2, T + 0.16), (0.3, H_CEIL - y - h / 2, 0.3), "steel", skip=("back", "top"))
    p.solid((0, y, T + d / 2), (w, h, d))
    return p


def piece_scrubber_fan():
    p = P(KIT, "scrubber_fan", "dynamic")
    p.tube((0, 0, -0.02), (0, 0, 0.02), 0.04, 8, "steel", caps=True)
    for k in range(4):
        a = math.tau * k / 4
        u = (math.cos(a), math.sin(a), 0.0)
        t = (-math.sin(a), math.cos(a), 0.0)
        root, tip = vmul(u, 0.035), vmul(u, 0.2)
        q = [vadd(vadd(root, vmul(t, 0.03)), (0, 0, 0.012)), vadd(vadd(tip, vmul(t, 0.06)), (0, 0, 0.016)),
             vadd(vadd(tip, vmul(t, -0.05)), (0, 0, -0.012)), vadd(vadd(root, vmul(t, -0.03)), (0, 0, -0.012))]
        p.quad(q[0], q[1], q[2], q[3], "steel", (0, 0, 1))
        p.quad(q[3], q[2], q[1], q[0], "steel", (0, 0, -1))
    return p


def piece_scrubber_hatch():
    """Cartridge hatch: hinged at the origin (its left edge), opening about y; a yellow
    pull on the right."""
    p = P(KIT, "scrubber_hatch", "dynamic")
    w, h = 0.3, 0.38
    p.box((w / 2, 0, 0.008), (w, h, 0.016), "machine")
    for k in range(4):
        p.box((w / 2, -0.12 + k * 0.08, 0.017), (w - 0.08, 0.012, 0.003), "black", skip=("back",))
    p.tube((w - 0.04, -0.07, 0.03), (w - 0.04, 0.07, 0.03), 0.011, 6, "yellow", caps=True)
    for yy in (-0.07, 0.07):
        p.tube((w - 0.04, yy, 0.016), (w - 0.04, yy, 0.03), 0.007, 5, "yellow")
    p.tube((0, -h / 2 + 0.03, 0.01), (0, h / 2 - 0.03, 0.01), 0.008, 6, "steel", caps=True)
    return p


PUR_Y = 1.3


def piece_purifier():
    """Water purifier on the wall: housing, pump, the filter canister's mount underneath
    (the canister is separate), a spigot (its tap handle is separate) over a steel basin,
    pipes up to the ceiling and down to the cistern. Front of the housing at z = T + 0.26."""
    p = P(KIT, "purifier", "wall_item")
    y = PUR_Y
    f = T + 0.26
    p.box((0, y, T + 0.13), (0.52, 0.36, 0.26), "machine", skip=("back",))
    p.box((0, y + 0.19, T + 0.13), (0.54, 0.02, 0.28), "steel", skip=("back",))
    # canister mount (the canister screws on from below)
    p.tube((-0.13, y - 0.18, T + 0.13), (-0.13, y - 0.2, T + 0.13), 0.07, 12, "steel", caps=True)
    p.anchors["canister"] = (-0.13, y - 0.2, T + 0.13)
    # pump
    p.tube((0.06, y - 0.26, T + 0.11), (0.24, y - 0.26, T + 0.11), 0.065, 10, "machine", caps=True)
    p.tube((0.04, y - 0.26, T + 0.11), (0.06, y - 0.26, T + 0.11), 0.075, 10, "steel", caps=True)
    p.tube((0.15, y - 0.2, T + 0.11), (0.15, y - 0.18, T + 0.11), 0.03, 6, "steel")
    # spigot and basin
    sx = 0.15
    p.pipe([(sx, y - 0.02, f - 0.01), (sx, y - 0.02, f + 0.1), (sx, y - 0.12, f + 0.1)], 0.016, 8, "steel", bend=0.03)
    p.tube((sx, y - 0.12, f + 0.1), (sx, y - 0.15, f + 0.1), 0.012, 8, "steel", caps=True)
    p.tube((sx, y - 0.005, f + 0.1), (sx, y + 0.02, f + 0.1), 0.02, 8, "steel", caps=True)
    p.anchors["tap"] = (sx, y + 0.02, f + 0.1)
    p.anchors["spout"] = (sx, y - 0.155, f + 0.1)
    by = y - 0.56
    bz = f + 0.05
    bw, bd, bh = 0.34, 0.28, 0.1
    p.box((sx, by, bz), (bw, 0.012, bd), "steel", skip=())
    for sxx in (-1, 1):
        p.box((sx + sxx * bw / 2, by + bh / 2, bz), (0.012, bh, bd), "steel", skip=())
    for szz in (-1, 1):
        p.box((sx, by + bh / 2, bz + szz * bd / 2), (bw, bh, 0.012), "steel", skip=())
    p.quad((sx - bw / 2 + 0.01, by + 0.02, bz - bd / 2 + 0.01), (sx + bw / 2 - 0.01, by + 0.02, bz - bd / 2 + 0.01),
           (sx + bw / 2 - 0.01, by + 0.02, bz + bd / 2 - 0.01), (sx - bw / 2 + 0.01, by + 0.02, bz + bd / 2 - 0.01),
           "water", (0, 1, 0))
    p.anchors["basin"] = (sx, by + 0.02, bz)
    for sxx in (-1, 1):
        p.pipe([(sx + sxx * 0.12, by - 0.005, T + 0.005), (sx + sxx * 0.12, by - 0.005, bz + 0.08),
                (sx + sxx * 0.12, by - 0.12, T + 0.005)], 0.008, 4, "steel", bend=0.0)
    p.pipe([(sx, by, bz), (sx, by - 0.2, bz), (sx, by - 0.3, T + 0.05), (sx, 0.0, T + 0.05)], 0.018, 6, "steel", bend=0.05)
    # supply from above, return to the cistern below
    p.pipe([(-0.18, y + 0.2, T + 0.08), (-0.18, H_CEIL, T + 0.08)], 0.022, 8, "steel", flanges=True)
    p.pipe([(0.24, y - 0.05, T + 0.05), (0.32, y - 0.05, T + 0.05), (0.32, 0.0, T + 0.05)], 0.02, 8, "steel", bend=0.05)
    p.anchors["switch"] = (-0.17, y + 0.06, f)
    p.anchors["lamp"] = (-0.04, y + 0.1, f)
    p.solid((0, y - 0.05, T + 0.15), (0.56, 0.5, 0.3))
    p.solid((sx, by + 0.05, bz), (bw, bh, bd))
    return p


def piece_purifier_canister():
    """The purifier's filter canister: a clear bowl with the ceramic filter candle inside
    and a yellow grip ring at the top; origin at the top, hanging down -y."""
    p = P(KIT, "purifier_canister", "dynamic")
    p.lathe([(0.0, -0.3), (0.05, -0.3), (0.058, -0.29), (0.058, -0.04)], 12, "glass_clear")
    p.lathe([(0.064, -0.045), (0.066, -0.035), (0.066, 0.0), (0.0, 0.0)], 12, "yellow")
    p.tube((0, -0.04, 0), (0, -0.27, 0), 0.03, 8, "ceramic", caps=True)
    return p


def piece_purifier_tap():
    """Quarter-turn tap handle: hub with a yellow lever along +x; turns about y."""
    p = P(KIT, "purifier_tap", "dynamic")
    p.tube((0, 0, 0), (0, 0.02, 0), 0.014, 8, "steel", caps=True)
    p.box((0.04, 0.015, 0), (0.08, 0.012, 0.018), "yellow")
    p.tube((0.08, 0.015, -0.0), (0.095, 0.015, 0), 0.011, 6, "yellow", caps=True)
    return p


def piece_water_stream():
    """Running water: a thin column one metre down -y (the game stretches it)."""
    p = P(KIT, "water_stream", "dynamic")
    p.tube((0, 0, 0), (0, -1.0, 0), 0.006, 5, "water", caps=False)
    return p


# =========================================================================== hazards

def piece_rad_drum():
    """A leaking waste drum, dented, with a radiation sticker; it sits in a slick of
    glowing seepage (the slick is separate: rad_slick)."""
    p = P(KIT, "rad_drum", "prop")
    r, h = 0.29, 0.88
    m = p.mark()
    p.lathe([(0, 0), (r - 0.01, 0), (r, 0.02), (r, 0.12), (r + 0.012, 0.14), (r, 0.16), (r, 0.44),
             (r + 0.012, 0.46), (r, 0.48), (r, h - 0.12), (r + 0.012, h - 0.1), (r, h - 0.08), (r, h - 0.02),
             (r - 0.012, h), (0, h)], 14, "drum")
    rng = __import__("random").Random(3)

    def dent(q):
        a = math.atan2(q[2], q[0])
        k = math.exp(-((a - 2.2) / 0.35) ** 2) * math.exp(-((q[1] - 0.55) / 0.15) ** 2)
        s = 1.0 - 0.09 * k
        return (q[0] * s, q[1], q[2] * s)
    p.xform_since(m, dent)
    # sticker on the side facing +z
    p.quad((-0.11, 0.66, r + 0.004), (0.11, 0.66, r + 0.004), (0.11, 0.44, r + 0.004), (-0.11, 0.44, r + 0.004),
           "rad_label", (0, 0, 1))
    p.tube((0.12, h, -0.1), (0.12, h + 0.02, -0.1), 0.03, 6, "drum", caps=True)
    del rng
    p.solid((0, h / 2, 0), (2 * r, h, 2 * r))
    return p


def piece_rad_slick():
    """Seepage on the floor round a drum: a flat irregular puddle (drawn glowing)."""
    p = P(KIT, "rad_slick", "dynamic")
    n = 12
    island = p.new_island()
    pts = []
    for i in range(n):
        a = math.tau * i / n
        rr = 0.55 + 0.18 * math.sin(a * 3 + 1.0) + 0.1 * math.sin(a * 5)
        pts.append((math.cos(a) * rr + 0.25, 0.004, math.sin(a) * rr * 0.8 + 0.15))
    vs = [p.bm.verts.new(B(q)) for q in pts]
    p._face(vs, [(q[0], q[2]) for q in pts], "water", island, (0, 1, 0))
    return p


def piece_jagged_metal():
    """A torn sheet of corrugated steel leaning out of the floor at shin-to-chest height,
    its top ripped into sharp tongues. Origin on the floor; it leans out towards +z."""
    p = P(KIT, "jagged_metal", "prop")
    rng = __import__("random").Random(9)
    cols = 7
    w = 0.9
    tilt = 0.5
    up = (0.0, math.cos(tilt), math.sin(tilt))
    n_front = (0.0, -math.sin(tilt), math.cos(tilt))
    n_back = vmul(n_front, -1.0)
    tops = [0.85 + rng.uniform(-0.2, 0.25) for _ in range(cols + 1)]
    for k in range(cols):
        x0 = -w / 2 + k * w / cols
        x1 = x0 + w / cols
        z0 = 0.022 if k % 2 else -0.022
        z1 = -z0
        a = (x0, 0.0, z0)
        b = (x1, 0.0, z1)
        c = vadd((x1, 0.0, z1), vmul(up, tops[k + 1]))
        d = vadd((x0, 0.0, z0), vmul(up, tops[k]))
        p.quad(d, c, b, a, "sheet", n_front)
        p.quad(c, d, a, b, "sheet", n_back)
        tip = vadd(((x0 + x1) / 2 + rng.uniform(-0.03, 0.03), 0.0, 0.0),
                   vmul(up, max(tops[k], tops[k + 1]) + rng.uniform(0.07, 0.18)))
        for vs, n in (((d, c, tip), n_front), ((c, d, tip), n_back)):
            island = p.new_island()
            verts = [p.bm.verts.new(B(q)) for q in vs]
            p._face(verts, [(q[0], q[1]) for q in vs], "sheet", island, n)
    p.box((0, 0.05, 0.05), (1.0, 0.1, 0.32), "sheet", skip=("bottom",))
    p.solid((0, 0.45, 0.25), (0.95, 0.9, 0.5))
    return p


# =========================================================================== bathroom

def piece_toilet():
    """Toilet against a wall (back towards -z): bowl, seat, cistern with a yellow flush
    lever. Origin floor centre."""
    p = P(KIT, "toilet", "prop")
    m = p.mark()
    p.lathe([(0.0, 0.0), (0.12, 0.0), (0.13, 0.08), (0.15, 0.25), (0.19, 0.38), (0.19, 0.4), (0.15, 0.4),
             (0.11, 0.3), (0.0, 0.28)], 14, "ceramic")
    p.xform_since(m, lambda q: (q[0], q[1], q[2] * 1.3 + 0.05))
    m = p.mark()
    p.lathe([(0.15, 0.4), (0.195, 0.4), (0.195, 0.42), (0.15, 0.42), (0.15, 0.4)], 14, "black", join=False)
    p.xform_since(m, lambda q: (q[0], q[1], q[2] * 1.3 + 0.05))
    p.box((0, 0.6, -0.21), (0.42, 0.38, 0.17), "ceramic")
    p.box((0, 0.805, -0.21), (0.45, 0.03, 0.19), "ceramic")
    p.box((0.17, 0.74, -0.115), (0.07, 0.02, 0.03), "yellow")
    p.anchors["flush"] = (0.17, 0.74, -0.11)
    p.tube((0, 0.41, -0.21), (0, 0.41, -0.3), 0.04, 8, "ceramic", caps=True)
    p.solid((0, 0.21, 0.05), (0.38, 0.42, 0.5))
    p.solid((0, 0.6, -0.21), (0.45, 0.42, 0.19))
    return p


SINK_Y = 0.86


def piece_sink():
    """Wall basin (wall item): ceramic bowl on brackets, a steel tap block at the back (its
    yellow handle is separate: purifier_tap), a drain pipe to the floor."""
    p = P(KIT, "sink", "wall_item")
    y = SINK_Y
    z = T + 0.22
    p.box((0, y - 0.07, z), (0.52, 0.04, 0.4), "ceramic")
    for sx in (-1, 1):
        p.box((sx * 0.245, y, z), (0.03, 0.14, 0.4), "ceramic")
    for sz in (-1, 1):
        p.box((0, y, z + sz * 0.185), (0.52, 0.14, 0.03), "ceramic")
    p.quad((-0.23, y - 0.045, z - 0.17), (0.23, y - 0.045, z - 0.17), (0.23, y - 0.045, z + 0.17),
           (-0.23, y - 0.045, z + 0.17), "water", (0, 1, 0))
    for sx in (-1, 1):
        p.box((sx * 0.18, y - 0.15, T + 0.12), (0.03, 0.16, 0.22), "steel")
    p.box((0, y + 0.1, T + 0.05), (0.2, 0.08, 0.08), "steel")
    p.pipe([(0, y + 0.1, T + 0.09), (0, y + 0.1, T + 0.17), (0, y + 0.04, T + 0.17)], 0.012, 6, "steel", bend=0.02)
    p.anchors["tap"] = (0.07, y + 0.14, T + 0.05)
    p.anchors["spout"] = (0, y + 0.035, T + 0.17)
    p.anchors["basin"] = (0, y - 0.045, z)
    p.pipe([(0, y - 0.09, z), (0, y - 0.3, z), (0, y - 0.35, T + 0.05), (0, 0.0, T + 0.05)], 0.02, 6, "steel", bend=0.04)
    p.solid((0, y, z), (0.52, 0.18, 0.4))
    return p


def piece_shower():
    """Shower in a corner (walls at -x and -z): tray, riser and head on the back wall, a
    yellow valve (separate turning: anchor valve), a curtain on a rail round the two open
    sides, half drawn. Origin at the tray's floor centre."""
    p = P(KIT, "shower", "prop")
    w = 0.9
    p.box((0, 0.04, 0), (w, 0.08, w), "ceramic", skip=("bottom",))
    p.quad((-w / 2 + 0.05, 0.081, -w / 2 + 0.05), (w / 2 - 0.05, 0.081, -w / 2 + 0.05), (w / 2 - 0.05, 0.081, w / 2 - 0.05),
           (-w / 2 + 0.05, 0.081, w / 2 - 0.05), "steel", (0, 1, 0))
    p.tube((0, 0.082, 0), (0, 0.085, 0), 0.04, 8, "black", caps=True)
    bz = -w / 2 + 0.03
    p.tube((0.0, 0.08, bz), (0.0, 2.0, bz), 0.016, 6, "steel", caps=True)
    p.pipe([(0.0, 1.98, bz), (0.0, 2.05, bz + 0.05), (0.0, 2.0, bz + 0.25)], 0.014, 6, "steel", bend=0.04)
    p.tube((0.0, 2.0, bz + 0.25), (0.0, 1.95, bz + 0.25), 0.06, 10, "steel", caps=True)
    p.anchors["head"] = (0.0, 1.94, bz + 0.25)
    p.box((0.0, 1.15, bz + 0.03), (0.12, 0.12, 0.04), "steel")
    p.anchors["valve"] = (0.0, 1.15, bz + 0.05)
    rail = 2.05
    p.tube((w / 2, rail, -w / 2), (w / 2, rail, w / 2), 0.01, 5, "steel", caps=True)
    p.tube((-w / 2, rail, w / 2), (w / 2, rail, w / 2), 0.01, 5, "steel", caps=True)
    # curtain, bunched near the corner of the open sides
    for k in range(5):
        a = (w / 2, rail - 0.03, w / 2 - k * 0.07)
        b = (w / 2 + (0.03 if k % 2 else -0.03), rail - 0.03, w / 2 - (k + 1) * 0.07)
        p.quad(a, b, (b[0], 0.3, b[2]), (a[0], 0.3, a[2]), "curtain", (1, 0, 0))
        p.quad(b, a, (a[0], 0.3, a[2]), (b[0], 0.3, b[2]), "curtain", (-1, 0, 0))
    p.solid((0, 0.04, 0), (w, 0.08, w))
    p.solid((w / 2, 1.2, 0.25), (0.06, 1.8, 0.4))
    return p


def piece_mirror():
    p = P(KIT, "mirror", "wall_item")
    y = 1.55
    p.box((0, y, T + 0.012), (0.42, 0.56, 0.024), "steel", skip=("back",))
    p.quad((-0.19, y + 0.26, T + 0.025), (0.19, y + 0.26, T + 0.025), (0.19, y - 0.26, T + 0.025),
           (-0.19, y - 0.26, T + 0.025), "mirror", (0, 0, 1))
    p.box((0, y - 0.31, T + 0.05), (0.42, 0.02, 0.1), "ceramic")
    return p


# =========================================================================== hangar

def piece_hangar_truck():
    """A truck under a tarp, parked for good: the cab's nose and the wheels show under
    the cover. 5.2 long (along x, nose at +x), 2.2 wide. Origin floor centre."""
    p = P(KIT, "hangar_truck", "prop")
    rng = __import__("random").Random(17)
    for x in (-1.8, -0.7, 1.75):
        for sz in (-1, 1):
            p.tube((x, 0.45, sz * 0.95), (x, 0.45, sz * 1.1), 0.45, 12, "rubber", caps=True)
            p.tube((x, 0.45, sz * 1.1), (x, 0.45, sz * 1.115), 0.25, 10, "steel", caps=True)
    p.box((0, 0.75, 0), (5.0, 0.3, 1.9), "machine", skip=())
    p.box((2.55, 0.85, 0), (0.12, 0.5, 2.0), "steel")
    for k in range(6):
        p.box((2.62, 1.05 + k * 0.05, 0), (0.02, 0.025, 1.2), "black", skip=("back",))
    # tarp: cab and cargo humps, sagging folds, hanging skirts
    p.rbox((1.65, 1.75, 0), (1.9, 1.5, 2.25), (0, 0, -3), "tarp")
    p.rbox((-1.0, 1.85, 0), (3.6, 1.75, 2.3), (0, 0, 1), "tarp")
    for k in range(7):
        x = -2.6 + k * 0.75 + rng.uniform(-0.1, 0.1)
        for sz in (-1, 1):
            p.rbox((x, 1.05, sz * 1.16), (0.7, 0.75, 0.05), (rng.uniform(-6, 6), 0, sz * rng.uniform(4, 9)), "tarp")
    p.rbox((-1.0, 2.75, 0.3), (2.4, 0.1, 1.2), (8, 0, 2), "tarp")
    p.rbox((1.4, 2.53, -0.3), (1.2, 0.08, 1.0), (-6, 10, 0), "tarp")
    p.solid((0, 1.3, 0), (5.3, 2.6, 2.3))
    return p


def piece_rollup_door():
    """The hangar's vehicle door, shut and buried: a corrugated shutter 3.6 m wide in its
    rails with the roller box over it, earth and sand pushed in under its sagging foot.
    Wall item spanning 3.6 m centred on its origin."""
    p = P(KIT, "rollup_door", "wall_item")
    w, h = 3.6, 3.7
    z = T + 0.04
    p.quad((-w / 2, h, z), (w / 2, h, z), (w / 2, 0.0, z + 0.06), (-w / 2, 0.0, z + 0.06), "corrugated", (0, 0, 1))
    for k in range(9):
        y = 0.2 + k * 0.4
        p.box((0, y, z + 0.02 + 0.06 * (1 - y / h)), (w, 0.03, 0.025), "corrugated", skip=("back",))
    for sx in (-1, 1):
        p.box((sx * (w / 2 + 0.06), h / 2, T + 0.06), (0.12, h, 0.12), "steel", skip=("back",))
    p.box((0, h + 0.25, T + 0.25), (w + 0.4, 0.5, 0.5), "machine", skip=("back",))
    rng = __import__("random").Random(23)
    for k in range(9):
        x = -w / 2 + 0.2 + k * (w - 0.4) / 8 + rng.uniform(-0.1, 0.1)
        hh = rng.uniform(0.25, 0.55)
        p.rbox((x, hh * 0.35, z + 0.35 + rng.uniform(0, 0.25)), (0.75, hh, 0.9), (rng.uniform(-18, 18), rng.uniform(0, 90), rng.uniform(-12, 12)), "dirt")
    p.rbox((0, 0.12, z + 0.95), (2.6, 0.24, 0.9), (6, 0, 0), "dirt")
    p.solid((0, h / 2, T + 0.1), (w + 0.3, h, 0.2))
    p.solid((0, 0.3, z + 0.55), (w, 0.6, 1.1))
    return p


PIECES = [piece_gauge_panel, piece_gauge_needle, piece_warn_lens,
          piece_gen_handle, piece_gen_cord, piece_gen_cap, piece_gen_fan, piece_toggle_base, piece_toggle_lever,
          piece_lamp_green, piece_lamp_amber, piece_scrubber, piece_scrubber_fan, piece_scrubber_hatch,
          piece_purifier, piece_purifier_canister, piece_purifier_tap, piece_water_stream,
          piece_rad_drum, piece_rad_slick, piece_jagged_metal,
          piece_toilet, piece_sink, piece_shower, piece_mirror, piece_hangar_truck, piece_rollup_door]


if __name__ == "__main__":
    a = sys.argv[1:]
    if "--" in a:
        a = a[a.index("--") + 1:]
    KIT.main(a, PIECES)
