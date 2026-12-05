"""Loot-item kit: every item you can pick up, as a closed low-poly model (items are
physics objects, so they get seen from every side), with its own atlas.

    python3 tools/blender/kit_items.py            # atlas + pieces
    python3 tools/blender/kit_items.py pieces

The atlas is an 8 x 8 grid of 128 px cells (most items are a hand's width, so their
materials need far less room than walls). Items are modelled at real size, origin at the
bottom centre, then scaled up by ITEM_SCALE so they read better on a phone screen.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import items_materials as M  # noqa: E402
import kitlib  # noqa: E402
from kitlib import P as _P, vadd, vsub, vmul, vnorm, scale_piece  # noqa: E402

ITEM_SCALE = 1.25

# name: (column, row, world size (w, h) m, mode, metal, material fn or None for drawn)
_TILES = [
    ("tin", True, M.tin), ("plastic", False, M.plastic), ("enamel", True, M.enamel), ("linen", False, M.linen),
    ("paper", False, M.paper), ("cardboard", False, M.cardboard), ("gunmetal", True, M.gunmetal),
    ("armory", True, M.armory), ("canvas", False, M.canvas), ("red", True, M.red), ("yellow", True, M.yellow),
    ("steel", True, M.steel), ("rubber", False, M.rubber), ("wood", False, M.wood), ("olive", True, M.olive),
    ("glass_green", True, M.glass_green), ("glass_brown", True, M.glass_brown), ("glass_clear", True, M.glass_clear),
    ("brass", True, M.brass), ("copper", True, M.copper), ("rope", False, M.rope), ("wax", False, M.wax),
    ("foil", True, M.foil), ("tape", False, M.tape), ("white_plastic", False, M.white_plastic),
    ("black_plastic", False, M.black_plastic), ("ceramic", False, M.ceramic), ("bakelite", True, M.bakelite),
    ("cloth", False, M.cloth), ("fruit", False, M.fruit), ("olive_drab", True, M.olive_drab),
    ("blue_plastic", False, M.blue_plastic), ("matte_rubber", False, M.matte_rubber),
]
_DRAWN = ["lbl_medcross", "lbl_can", "lbl_battery", "lbl_filter", "card_red", "card_blue", "card_green",
          "logbook", "lbl_water", "lbl_ration", "lbl_matches", "lbl_iodine", "lbl_tablets", "lbl_antiseptic",
          "lbl_preserves", "lbl_ammo", "valve_glass", "lbl_scrubber", "lbl_purifier"]
CELLS = {}
for _i, (_n, _metal, _fn) in enumerate(_TILES):
    CELLS[_n] = (_i % 8, _i // 8, (0.3, 0.3) if _n != "wood" else (0.5, 0.5), "tile", _metal, _fn)
for _j, _n in enumerate(_DRAWN):
    _i = len(_TILES) + _j
    CELLS[_n] = (_i % 8, _i // 8, (1.0, 1.0), "fill", _n in ("valve_glass",), None)

KIT = kitlib.Kit("items", CELLS, drawn={n: getattr(M, n) for n in _DRAWN}, grid=8)


def item(name, build):
    def fn():
        p = _P(KIT, name, "item")
        build(p)
        scale_piece(p, ITEM_SCALE)
        return p
    return fn


def lay_x(p, mark, lift):
    """Turn what was built since `mark` (along +y) to lie along +x, `lift` m off the ground."""
    p.xform_since(mark, lambda q: (q[1], -q[0] + lift, q[2]))


# =========================================================================== food & water

def _can(p):
    p.lathe([(0, 0), (0.034, 0), (0.037, 0.004), (0.037, 0.008), (0.037, 0.098), (0.037, 0.102),
             (0.035, 0.106), (0.031, 0.103), (0, 0.103)], 10,
            ["tin", "tin", "tin", "lbl_can", "tin", "tin", "tin", "tin"])


def _bottle(p):
    p.lathe([(0, 0), (0.036, 0), (0.04, 0.008), (0.04, 0.045), (0.04, 0.135), (0.04, 0.15), (0.03, 0.178),
             (0.017, 0.194), (0.017, 0.2)], 10,
            ["plastic", "plastic", "plastic", "lbl_water", "plastic", "plastic", "plastic", "plastic"])
    p.lathe([(0, 0.198), (0.019, 0.198), (0.019, 0.22), (0.016, 0.224), (0, 0.224)], 8, "red")


def _ration(p):
    p.box((0, 0.0125, 0), (0.14, 0.025, 0.05), "foil", face_cells={"top": "lbl_ration"})
    for sx in (-1, 1):
        p.box((sx * 0.076, 0.0125, 0), (0.012, 0.006, 0.054), "foil")


def _jar(p):
    p.lathe([(0, 0), (0.04, 0), (0.045, 0.008), (0.045, 0.035), (0.045, 0.075), (0.045, 0.095),
             (0.036, 0.105), (0.036, 0.11)], 10,
            ["glass_clear", "glass_clear", "fruit", "lbl_preserves", "fruit", "glass_clear", "glass_clear"])
    p.lathe([(0, 0.108), (0.039, 0.108), (0.039, 0.124), (0.036, 0.127), (0, 0.127)], 10, "tin")


def _canteen(p):
    m = p.mark()
    p.lathe([(0, 0), (0.05, 0), (0.058, 0.01), (0.062, 0.03), (0.062, 0.15), (0.056, 0.17), (0.036, 0.185),
             (0.017, 0.19)], 10, ["canvas", "canvas", "canvas", "canvas", "canvas", "olive_drab", "olive_drab"])
    p.xform_since(m, lambda q: (q[0], q[1], q[2] * 0.62))
    p.lathe([(0.017, 0.189), (0.017, 0.204), (0, 0.204)], 8, "tin")
    p.lathe([(0, 0.2), (0.021, 0.2), (0.021, 0.222), (0.018, 0.226), (0, 0.226)], 8, "black_plastic")
    p.pipe([(0.02, 0.215, 0.0), (0.04, 0.21, 0.0), (0.045, 0.19, 0.0)], 0.0025, 4, "tin", caps=(True, True))
    for sx in (-1, 1):   # cover seam and strap loop
        p.box((sx * 0.062, 0.09, 0), (0.006, 0.15, 0.012), "olive_drab")


def _tablets(p):
    p.lathe([(0, 0), (0.014, 0), (0.014, 0.012), (0.014, 0.075), (0.014, 0.08)], 8,
            ["white_plastic", "white_plastic", "lbl_tablets", "white_plastic"])
    p.lathe([(0, 0.078), (0.016, 0.078), (0.016, 0.094), (0.013, 0.097), (0, 0.097)], 8, "blue_plastic")


# =========================================================================== medical

def _bandage(p):
    p.lathe([(0.012, 0), (0.033, 0), (0.033, 0.07), (0.012, 0.07), (0.012, 0)], 10,
            ["linen", "linen", "linen", "cardboard"], join=False)
    p.rbox((0.036, 0.03, 0.008), (0.004, 0.055, 0.03), (0, 0, 4), "linen")


def _pills(p):
    p.lathe([(0, 0), (0.022, 0), (0.022, 0.006), (0.022, 0.044), (0.022, 0.05), (0.019, 0.055)], 8,
            ["glass_brown", "glass_brown", "lbl_iodine", "glass_brown", "glass_brown"])
    p.lathe([(0, 0.053), (0.024, 0.053), (0.024, 0.072), (0.021, 0.076), (0, 0.076)], 8, "white_plastic")


def _medkit(p):
    w, h, d = 0.26, 0.09, 0.18
    p.box((0, h / 2, 0), (w, h, d), "enamel")
    p.box((0, 0.062, 0), (w + 0.004, 0.005, d + 0.004), "black_plastic", skip=("top", "bottom"))
    p.quad((-0.055, h + 0.002, -0.055), (0.055, h + 0.002, -0.055), (0.055, h + 0.002, 0.055),
           (-0.055, h + 0.002, 0.055), "lbl_medcross", (0, 1, 0))
    p.quad((-0.035, 0.05, d / 2 + 0.002), (0.035, 0.05, d / 2 + 0.002), (0.035, 0.015, d / 2 + 0.002),
           (-0.035, 0.015, d / 2 + 0.002), "lbl_medcross", (0, 0, 1))
    p.pipe([(-0.06, h, 0), (-0.06, h + 0.024, 0), (0.06, h + 0.024, 0), (0.06, h, 0)], 0.007, 6,
           "black_plastic", bend=0.012)
    for sx in (-1, 1):
        p.box((sx * 0.08, 0.064, d / 2 + 0.004), (0.026, 0.022, 0.008), "yellow")


def _antiseptic(p):
    p.lathe([(0, 0), (0.026, 0), (0.028, 0.006), (0.028, 0.015), (0.028, 0.065), (0.028, 0.075),
             (0.02, 0.09), (0.01, 0.098), (0.01, 0.106)], 8,
            ["glass_brown", "glass_brown", "glass_brown", "lbl_antiseptic", "glass_brown", "glass_brown",
             "glass_brown", "glass_brown"])
    p.lathe([(0, 0.104), (0.013, 0.104), (0.013, 0.116), (0.009, 0.12), (0.011, 0.135), (0.01, 0.148),
             (0.006, 0.156), (0, 0.158)], 8,
            ["black_plastic", "black_plastic", "black_plastic", "matte_rubber", "matte_rubber",
             "matte_rubber", "matte_rubber"])


def _iodine(p):
    p.box((0, 0.0225, 0), (0.07, 0.045, 0.035), "white_plastic",
          face_cells={"front": "lbl_iodine", "back": "lbl_iodine", "top": "cardboard", "bottom": "cardboard"})


def _filter(p):
    p.lathe([(0, 0), (0.05, 0), (0.055, 0.006), (0.055, 0.02), (0.055, 0.06), (0.055, 0.07), (0.045, 0.078),
             (0.026, 0.08), (0.026, 0.083), (0.028, 0.086), (0.026, 0.089), (0.028, 0.092), (0.026, 0.095),
             (0.026, 0.1), (0.022, 0.104), (0, 0.104)], 10,
            ["matte_rubber", "armory", "armory", "lbl_filter", "armory", "armory", "armory"] + ["tin"] * 8)


def _gas_mask(p):
    m = p.mark()
    p.lathe([(0, 0), (0.07, 0), (0.075, 0.02), (0.07, 0.05), (0.052, 0.074), (0.026, 0.088), (0, 0.092)], 12,
            "matte_rubber")
    p.xform_since(m, lambda q: (q[0] * 0.85, q[1], q[2] * 1.18))
    for sx in (-1, 1):   # eye lenses, tilted to the dome
        c = (sx * 0.033, 0.07, -0.036)
        n = vnorm((sx * 0.4, 1.0, -0.55))
        p.tube(vsub(c, vmul(n, 0.004)), vadd(c, vmul(n, 0.008)), 0.023, 10, "brass", caps=True)
        p.tube(vadd(c, vmul(n, 0.008)), vadd(c, vmul(n, 0.011)), 0.018, 10, "glass_green", caps=True)
    n = vnorm((0, 0.6, 1.0))
    base = (0, 0.06, 0.06)
    p.tube(base, vadd(base, vmul(n, 0.03)), 0.022, 8, "black_plastic", caps=True)
    p.tube(vadd(base, vmul(n, 0.03)), vadd(base, vmul(n, 0.06)), 0.036, 10, "armory", caps=True)
    p.tube(vadd(base, vmul(n, 0.06)), vadd(base, vmul(n, 0.064)), 0.03, 10, "matte_rubber", caps=True)
    p.pipe([(-0.06, 0.012, -0.01), (-0.085, 0.006, -0.07), (0, 0.006, -0.125), (0.085, 0.006, -0.07),
            (0.06, 0.012, -0.01)], 0.006, 4, "matte_rubber", caps=(True, True), bend=0.03)


def _scrubber_cartridge(p):
    """CO2 scrubber cartridge for the home air scrubber: a ribbed olive canister with a
    banded label and a wire carry handle."""
    p.lathe([(0, 0), (0.07, 0), (0.075, 0.008), (0.075, 0.03), (0.078, 0.036), (0.075, 0.042),
             (0.075, 0.2), (0.078, 0.206), (0.075, 0.212), (0.075, 0.232), (0.06, 0.24), (0.02, 0.24),
             (0.02, 0.248), (0, 0.248)], 12,
            ["olive_drab", "olive_drab", "olive_drab", "olive_drab", "olive_drab", "lbl_scrubber", "olive_drab",
             "olive_drab", "olive_drab", "olive_drab", "steel", "steel", "steel"])
    p.pipe([(-0.05, 0.236, 0), (-0.05, 0.29, 0), (0.05, 0.29, 0), (0.05, 0.236, 0)], 0.004, 4, "steel", bend=0.02)


def _purifier_filter(p):
    """Ceramic filter candle for the purifier: white body, label band, brass nozzle."""
    p.lathe([(0, 0), (0.03, 0), (0.034, 0.008), (0.034, 0.05), (0.034, 0.12), (0.034, 0.17), (0.03, 0.178),
             (0.016, 0.18), (0.016, 0.2), (0.012, 0.21), (0, 0.21)], 10,
            ["ceramic", "ceramic", "lbl_purifier", "ceramic", "ceramic", "ceramic", "brass", "brass", "brass", "brass"])
    p.tube((0, 0.18, 0), (0, 0.186, 0), 0.026, 10, "matte_rubber", caps=True)


# =========================================================================== power & light

def _battery(p):
    p.box((0, 0.055, 0), (0.065, 0.11, 0.065), "lbl_battery", face_cells={"top": "black_plastic", "bottom": "black_plastic"})
    for sx in (-1, 1):
        x = sx * 0.018
        p.tube((x, 0.11, 0), (x, 0.118, 0), 0.006, 6, "brass", caps=True)
        p.pipe([(x, 0.118, 0), (x + 0.004, 0.122, 0.0), (x, 0.126, 0), (x - 0.004, 0.13, 0), (x, 0.134, 0)],
               0.0018, 4, "brass", caps=(True, True), bend=0.002)


def _bulb(p):
    p.lathe([(0, 0), (0.005, 0), (0.007, 0.003), (0.012, 0.005), (0.013, 0.008), (0.012, 0.011), (0.013, 0.014),
             (0.012, 0.017), (0.013, 0.02), (0.013, 0.025)], 8,
            ["black_plastic", "black_plastic"] + ["brass"] * 7)
    p.lathe([(0.013, 0.025), (0.02, 0.035), (0.03, 0.05), (0.032, 0.065), (0.028, 0.08), (0.018, 0.09),
             (0, 0.094)], 10, "glass_clear")


def _fuse(p):
    m = p.mark()
    p.lathe([(0, 0), (0.011, 0), (0.011, 0.008)], 8, "brass")
    p.lathe([(0.01, 0.008), (0.01, 0.048)], 8, "ceramic")
    p.lathe([(0.011, 0.048), (0.011, 0.056), (0, 0.056)], 8, "brass")
    p.box((0, -0.012, 0), (0.012, 0.024, 0.002), "brass")
    p.box((0, 0.068, 0), (0.012, 0.024, 0.002), "brass")
    p.xform_since(m, lambda q: (q[1] - 0.028, -q[0] + 0.011, q[2]))


def _candle(p):
    p.lathe([(0, 0), (0.02, 0), (0.02, 0.105), (0.018, 0.11), (0.012, 0.106), (0, 0.105)], 8, "wax")
    p.tube((0, 0.104, 0), (0.001, 0.118, 0.001), 0.0018, 4, "black_plastic", caps=True)
    for a, l in ((0.3, 0.035), (2.2, 0.05), (4.1, 0.025)):
        p.rbox((math.cos(a) * 0.0205, 0.105 - l / 2, math.sin(a) * 0.0205), (0.007, l, 0.007), (0, -math.degrees(a), 0), "wax")


def _matches(p):
    p.box((0, 0.0085, 0), (0.055, 0.017, 0.036), "cardboard", face_cells={"top": "lbl_matches", "bottom": "red"})
    p.box((0.016, 0.0085, 0), (0.05, 0.014, 0.032), "cardboard", skip=("top",))
    p.quad((-0.009, 0.0135, -0.015), (0.041, 0.0135, -0.015), (0.041, 0.0135, 0.015), (-0.009, 0.0135, 0.015),
           "wood", (0, 1, 0))
    for k in range(6):
        p.box((0.035, 0.0148, -0.0125 + k * 0.005), (0.006, 0.003, 0.004), "red")


def _radio_valve(p):
    p.lathe([(0, 0.008), (0.017, 0.008), (0.018, 0.012), (0.018, 0.028), (0.016, 0.031)], 10, "bakelite")
    p.lathe([(0.016, 0.03), (0.017, 0.038), (0.017, 0.082), (0.012, 0.092), (0.004, 0.098), (0, 0.1)], 10,
            "valve_glass")
    for k in range(4):
        a = math.tau * k / 4 + 0.4
        x, z = math.cos(a) * 0.009, math.sin(a) * 0.009
        p.tube((x, 0.0, z), (x, 0.009, z), 0.0016, 4, "brass", caps=True)


# =========================================================================== tools & materials

def _scrap(p):
    rng = random.Random(2)
    for k in range(4):
        p.tube((rng.uniform(-0.12, 0.12), 0.01 + k * 0.012, -0.12), (rng.uniform(-0.12, 0.12), 0.01 + k * 0.012, 0.12),
               0.008, 5, "steel", caps=True)
    p.rbox((0.02, 0.04, 0.0), (0.16, 0.006, 0.12), (8, 25, 4), "tin")
    p.rbox((-0.04, 0.055, 0.03), (0.1, 0.006, 0.09), (-6, 70, 10), "red")


def _parts(p):
    w, h, d = 0.2, 0.1, 0.15
    p.box((0, h / 2, 0), (w, h, d), "cardboard")
    for sz in (-1, 1):
        p.rbox((0, h + 0.03, sz * (d / 2 + 0.02)), (w, 0.07, 0.003), (sz * 35, 0, 0), "cardboard")
    p.rbox((-0.03, h + 0.012, 0.0), (0.09, 0.004, 0.06), (0, 15, 12), "olive")
    p.tube((0.05, h, -0.02), (0.05, h + 0.045, -0.02), 0.018, 8, "copper", caps=True)
    for k, c in enumerate(("red", "black_plastic", "yellow")):
        x = -0.06 + k * 0.035
        p.pipe([(x, h - 0.01, 0.03), (x + 0.01, h + 0.05, 0.03), (x + 0.04, h + 0.06, 0.05)], 0.004, 4, c,
               caps=(True, True), bend=0.02)


def _ammo(p):
    w, h, d = 0.25, 0.16, 0.1
    p.box((0, h / 2, 0), (w, h, d), "olive_drab", face_cells={"front": "lbl_ammo", "back": "lbl_ammo"})
    p.box((0, h + 0.008, 0), (w + 0.01, 0.016, d + 0.01), "olive_drab")
    p.box((0, h + 0.02, 0), (0.1, 0.008, 0.022), "gunmetal")
    p.box((w / 2 + 0.008, h - 0.02, 0), (0.016, 0.05, 0.05), "gunmetal")


def _fuel(p):
    w, h, d = 0.33, 0.36, 0.15
    p.box((0, h / 2, 0), (w, h, d), "red")
    for sz in (-1, 1):
        for rz in (38, -38):
            p.rbox((0, h / 2, sz * (d / 2 + 0.003)), (0.36, 0.024, 0.006), (0, 0, rz), "red")
    for x in (-0.13, -0.04, 0.05):
        p.tube((x, h, 0), (x, h + 0.05, 0), 0.011, 6, "red")
    p.tube((-0.14, h + 0.05, 0), (0.06, h + 0.05, 0), 0.013, 6, "red", caps=True)
    p.tube((0.12, h, 0), (0.12, h + 0.04, 0), 0.025, 8, "tin", caps=True)
    p.box((0.12, h + 0.045, 0), (0.06, 0.01, 0.02), "tin")


def _duct_tape(p):
    p.lathe([(0.038, 0), (0.056, 0), (0.056, 0.05), (0.038, 0.05), (0.038, 0)], 12,
            ["tape", "tape", "tape", "cardboard"], join=False)
    p.rbox((0.058, 0.02, 0.01), (0.003, 0.05, 0.045), (0, 0, 6), "tape")


def _wire_spool(p):
    p.lathe([(0.012, 0), (0.05, 0), (0.05, 0.008), (0.04, 0.008), (0.04, 0.052), (0.05, 0.052), (0.05, 0.06),
             (0.012, 0.06), (0.012, 0)], 12,
            ["bakelite", "bakelite", "bakelite", "copper", "bakelite", "bakelite", "bakelite", "bakelite"], join=False)
    p.pipe([(0.04, 0.03, 0.0), (0.06, 0.028, 0.02), (0.08, 0.02, 0.06), (0.07, 0.004, 0.1)], 0.002, 4, "copper",
           caps=(True, True), bend=0.02)


def _wrench(p):
    t = 0.008
    p.box((0.0, t / 2, 0), (0.15, t, 0.02), "steel")
    p.lathe([(0.011, 0), (0.02, 0), (0.02, t), (0.011, t), (0.011, 0)], 10, "steel", c=(-0.088, 0, 0), join=False)
    p.box((0.083, t / 2, 0), (0.02, t, 0.042), "steel")
    for sz in (-1, 1):
        p.rbox((0.101, t / 2, sz * 0.015), (0.024, t, 0.012), (0, sz * 12, 0), "steel")


def _screwdriver(p):
    m = p.mark()
    p.lathe([(0, 0), (0.012, 0), (0.014, 0.01), (0.014, 0.085), (0.01, 0.1), (0.005, 0.104)], 6,
            ["red", "red", "red", "red", "red"], join=False)
    p.tube((0, 0.104, 0), (0, 0.2, 0), 0.003, 6, "steel")
    p.box((0, 0.205, 0), (0.007, 0.012, 0.0016), "steel")
    lay_x(p, m, 0.014)
    p.xform_since(m, lambda q: (q[0] - 0.1, q[1], q[2]))


def _rope(p):
    pts = []
    turns, R, rr = 3, 0.075, 0.011
    for k in range(turns * 9 + 1):
        a = math.tau * k / 9
        pts.append((R * math.cos(a), rr + 0.019 * k / 9, R * math.sin(a)))
    pts.append((R + 0.07, rr, 0.06))
    p.pipe(pts, rr, 5, "rope", caps=(True, True), bend=0, island_len=0.45)


def _rags(p):
    for k, (rot, off) in enumerate(((4, (0, 0)), (-9, (0.01, 0.006)), (14, (-0.008, -0.004)))):
        p.rbox((off[0], 0.007 + k * 0.012, off[1]), (0.18, 0.012, 0.14), (0, rot, 0), "cloth")
    p.rbox((0.1, 0.02, 0.0), (0.05, 0.008, 0.12), (0, 0, -55), "cloth")


# =========================================================================== keys & objective

def _card(cell):
    def build(p):
        p.box((0, 0.002, 0), (0.086, 0.004, 0.054), "plastic", face_cells={"top": cell, "bottom": cell})
    return build


def _logbook(p):
    p.box((0, 0.0025, 0), (0.215, 0.005, 0.285), "logbook", face_cells={"top": "rubber", "bottom": "logbook"})
    p.box((0.004, 0.019, 0), (0.205, 0.028, 0.275), "paper")
    p.box((0, 0.0355, 0), (0.215, 0.005, 0.285), "logbook", face_cells={"bottom": "rubber"})
    p.box((-0.106, 0.019, 0), (0.006, 0.038, 0.287), "logbook")


ITEMS = [
    ("can_food", _can), ("water_bottle", _bottle), ("ration_bar", _ration), ("preserves_jar", _jar),
    ("canteen", _canteen), ("purification_tabs", _tablets),
    ("bandage", _bandage), ("pills", _pills), ("medkit", _medkit), ("antiseptic", _antiseptic),
    ("iodine_tablets", _iodine), ("filter_cartridge", _filter), ("gas_mask", _gas_mask),
    ("battery", _battery), ("light_bulb", _bulb), ("fuse", _fuse), ("candle", _candle), ("matches", _matches),
    ("radio_valve", _radio_valve), ("scrubber_cartridge", _scrubber_cartridge), ("purifier_filter", _purifier_filter),
    ("scrap", _scrap), ("parts", _parts), ("ammo_box", _ammo), ("fuel_can", _fuel), ("duct_tape", _duct_tape),
    ("wire_spool", _wire_spool), ("wrench", _wrench), ("screwdriver", _screwdriver), ("rope", _rope),
    ("rags", _rags),
    ("keycard_red", _card("card_red")), ("keycard_blue", _card("card_blue")), ("keycard_green", _card("card_green")),
    ("logbook", _logbook),
]
PIECES = [item(n, b) for n, b in ITEMS]


if __name__ == "__main__":
    a = sys.argv[1:]
    if "--" in a:
        a = a[a.index("--") + 1:]
    KIT.main(a, PIECES)
