"""Derelict props kit: med bay and armory furniture, rubble and debris, the keycard door
leaf, loot containers (body + lid) and every loot item. Its own atlas (clean, rusted,
water-damaged), same pipeline as the bunker kit (see kitlib.py).

    python3 tools/blender/kit_derelict.py            # atlas + pieces
    python3 tools/blender/kit_derelict.py pieces

Containers: the body's "lid" anchor is the hinge; the lid piece is modelled with its
origin on that hinge, closed, so Godot just rotates it about x to open.
Items: origin at the bottom centre, resting on whatever they are placed on.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bunker_materials as BM  # noqa: E402
import derelict_materials as D  # noqa: E402
import kitlib  # noqa: E402
from kitlib import H, T, P as _P, vadd  # noqa: E402

CELLS = {
    "enamel":    (0, 0, (1.0, 1.0), "tile", True, D.enamel),
    "linen":     (1, 0, (1.0, 1.0), "tile", False, D.linen),
    "rubble":    (2, 0, (1.5, 1.5), "tile", False, D.rubble),
    "rebar":     (3, 0, (0.5, 0.5), "tile", True, D.rebar),
    "paper":     (0, 1, (0.3, 0.3), "tile", False, D.paper),
    "cardboard": (1, 1, (0.6, 0.6), "tile", False, D.cardboard),
    "gunmetal":  (2, 1, (0.6, 0.6), "tile", True, D.gunmetal),
    "armory":    (3, 1, (1.0, 1.0), "tile", True, D.armory),
    "labels":    (0, 2, (1.0, 1.0), "fill", True, None),
    "cards":     (1, 2, (1.0, 1.0), "fill", True, None),
    "tin":       (2, 2, (0.5, 0.5), "tile", True, D.tin),
    "plastic":   (3, 2, (0.5, 0.5), "tile", False, D.plastic),
    "yellow":    (0, 3, (0.6, 0.6), "tile", True, BM.yellow),
    "door":      (1, 3, (1.38, 2.18), "fill", True, D.door),
    "canvas":    (2, 3, (1.0, 1.0), "tile", False, D.canvas),
    "red":       (3, 3, (0.6, 0.6), "tile", True, BM.red),
}
KIT = kitlib.Kit("derelict", CELLS, drawn={"labels": D.labels, "cards": D.cards})


def P(name, kind="prop"):
    return _P(KIT, name, kind)


def label_tube(p, a, b, r, sides, body_cell, label_cell, caps_cell):
    """A can or cartridge: label wrapped round the middle, caps at the ends."""
    p.tube(a, b, r, sides, label_cell, caps=False)
    for end, n in ((a, (0, -1, 0)), (b, (0, 1, 0))):
        p.tube(end, vadd(end, (0, 0.004 if n[1] > 0 else -0.004, 0)), r * 0.96, sides, caps_cell, caps=True)


# =========================================================================== med bay

def piece_cot():
    p = P("cot")
    w, l, y = 0.85, 1.95, 0.45
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.tube((sx * (w / 2 - 0.03), 0.06, sz * (l / 2 - 0.03)), (sx * (w / 2 - 0.03), y, sz * (l / 2 - 0.03)), 0.02, 6, "enamel")
            p.box((sx * (w / 2 - 0.03), 0.03, sz * (l / 2 - 0.03)), (0.05, 0.06, 0.05), "gunmetal", skip=("bottom",))
        p.box((sx * (w / 2 - 0.03), y, 0), (0.04, 0.05, l - 0.04), "enamel", skip=("front", "back"))
    for sz in (-1, 1):
        p.box((0, y, sz * (l / 2 - 0.03)), (w - 0.1, 0.05, 0.04), "enamel", skip=("left", "right"))
    p.box((0, y + 0.08, 0), (w - 0.1, 0.12, l - 0.1), "linen", skip=("bottom",))
    p.box((0, y + 0.17, -(l / 2 - 0.25)), (w - 0.3, 0.08, 0.3), "linen", skip=("bottom",))
    for sx in (-1, 1):
        p.tube((sx * (w / 2 - 0.03), y, -(l / 2 - 0.03)), (sx * (w / 2 - 0.03), 0.95, -(l / 2 - 0.03)), 0.018, 6, "enamel")
    p.tube((-(w / 2 - 0.03), 0.95, -(l / 2 - 0.03)), ((w / 2 - 0.03), 0.95, -(l / 2 - 0.03)), 0.018, 6, "enamel")
    p.solid((0, 0.3, 0), (w, 0.6, l))
    return p


def piece_med_cabinet():
    p = P("med_cabinet", "wall_item")
    y = 1.55
    p.box((0, y, T + 0.1), (0.6, 0.75, 0.2), "enamel", skip=("back",))
    p.box((0, y, T + 0.201), (0.004, 0.7, 0.003), "gunmetal", skip=("back",))
    p.quad((-0.27, y + 0.3, T + 0.203), (-0.05, y + 0.3, T + 0.203), (-0.05, y + 0.08, T + 0.203),
           (-0.27, y + 0.08, T + 0.203), "labels:0", (0, 0, 1))
    p.box((0.05, y - 0.05, T + 0.215), (0.02, 0.1, 0.025), "gunmetal")
    p.solid((0, y, T + 0.1), (0.6, 0.75, 0.2))
    return p


def piece_iv_stand():
    p = P("iv_stand")
    for i in range(4):
        a = math.tau * i / 4 + 0.4
        p.tube((0, 0.08, 0), (0.24 * math.cos(a), 0.02, 0.24 * math.sin(a)), 0.012, 4, "enamel")
    p.tube((0, 0.02, 0), (0, 1.85, 0), 0.013, 6, "enamel")
    p.tube((-0.14, 1.82, 0), (0.14, 1.82, 0), 0.01, 4, "enamel")
    p.box((0.12, 1.66, 0), (0.1, 0.18, 0.03), "plastic")
    p.tube((0.12, 1.57, 0), (0.04, 0.9, 0.05), 0.004, 3, "plastic")
    p.solid((0, 0.9, 0), (0.4, 1.8, 0.4))
    return p


def piece_med_cart():
    p = P("med_cart")
    w, h, d = 0.6, 0.85, 0.45
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.tube((sx * (w / 2 - 0.03), 0.04, sz * (d / 2 - 0.03)), (sx * (w / 2 - 0.03), h, sz * (d / 2 - 0.03)), 0.015, 5, "enamel")
    for y in (0.15, h):
        p.box((0, y, 0), (w, 0.025, d), "enamel")
    p.box((-0.12, h + 0.06, 0.02), (0.18, 0.1, 0.14), "cardboard", skip=("bottom",))
    for k in range(3):
        p.tube((0.08 + k * 0.06, h + 0.013, -0.08), (0.08 + k * 0.06, h + 0.08, -0.08), 0.022, 6, "plastic", caps=True)
    p.box((0.1, 0.2, 0), (0.3, 0.08, 0.25), "linen", skip=("bottom",))
    p.solid((0, h / 2, 0), (w, h, d))
    return p


# =========================================================================== armory

def piece_weapon_rack():
    """Wall rack with four rifles standing in it (generic, no real model)."""
    p = P("weapon_rack", "wall_item")
    w = 1.2
    p.box((0, 1.0, T + 0.015), (w, 1.4, 0.03), "armory", skip=("back",))
    p.box((0, 0.12, T + 0.17), (w, 0.08, 0.3), "armory", skip=("back",))
    p.box((0, 1.45, T + 0.12), (w, 0.05, 0.2), "armory", skip=("back",))
    for k in range(4):
        x = -0.45 + k * 0.3
        lean = -6.0
        p.rbox((x, 0.42, T + 0.17), (0.05, 0.5, 0.11), (lean, 0, 0), "gunmetal")
        p.rbox((x, 0.85, T + 0.14), (0.045, 0.36, 0.08), (lean, 0, 0), "gunmetal")
        p.rbox((x, 1.05, T + 0.11), (0.03, 0.14, 0.06), (lean, 0, 0), "gunmetal")
        p.tube((x, 1.0, T + 0.13), (x, 1.62, T + 0.07), 0.011, 5, "gunmetal")
    p.solid((0, 0.85, T + 0.17), (w, 1.7, 0.34))
    return p


def piece_ammo_crate():
    p = P("ammo_crate")
    w, h, d = 0.62, 0.32, 0.36
    p.box((0, h / 2, 0), (w, h, d), "armory", skip=("bottom",))
    p.box((0, h - 0.02, 0), (w + 0.01, 0.025, d + 0.01), "gunmetal", skip=("bottom",))
    for sx in (-1, 1):
        p.tube((sx * (w / 2 + 0.01), h * 0.6, -0.08), (sx * (w / 2 + 0.04), h * 0.6, 0.0), 0.01, 4, "canvas")
        p.tube((sx * (w / 2 + 0.04), h * 0.6, 0.0), (sx * (w / 2 + 0.01), h * 0.6, 0.08), 0.01, 4, "canvas")
    p.solid((0, h / 2, 0), (w, h, d))
    return p


# =========================================================================== rubble & debris

def _chunks(p, rng, n, spread, height, base_y=0.0):
    for _ in range(n):
        a = rng.uniform(0, math.tau)
        rr = math.sqrt(rng.random())
        x, z = math.cos(a) * rr * spread[0], math.sin(a) * rr * spread[1]
        top = height * (1.0 - rr ** 1.6)
        s = (rng.uniform(0.18, 0.42), rng.uniform(0.12, 0.3), rng.uniform(0.18, 0.4))
        y = base_y + max(s[1] * 0.4, rng.uniform(0.2, 1.0) * top)
        p.rbox((x, y, z), s, (rng.uniform(-30, 30), rng.uniform(0, 180), rng.uniform(-30, 30)), "rubble")


def piece_rubble_doorway():
    """Collapsed doorway: a heap filling a 1.4 m opening to the lintel, spilling both ways."""
    p = P("rubble_doorway", "fill")
    rng = random.Random(21)
    _chunks(p, rng, 34, (0.85, 0.9), 2.2)
    for k in range(5):
        x = rng.uniform(-0.6, 0.6)
        p.tube((x, rng.uniform(0.6, 1.8), rng.uniform(-0.2, 0.2)),
               (x + rng.uniform(-0.3, 0.3), rng.uniform(0.2, 2.1), rng.uniform(-0.5, 0.5)), 0.009, 4, "rebar")
    p.solid((0, 1.1, 0), (1.5, 2.2, 0.7))
    return p


def piece_rubble_small():
    p = P("rubble_small")
    rng = random.Random(4)
    _chunks(p, rng, 9, (0.32, 0.26), 0.3)
    p.solid((0, 0.12, 0), (0.6, 0.24, 0.5))
    return p


def piece_rubble_heap():
    """A big heap under a collapsed ceiling, about 1.4 m across."""
    p = P("rubble_heap")
    rng = random.Random(9)
    _chunks(p, rng, 22, (0.7, 0.65), 0.75)
    for k in range(3):
        p.tube((rng.uniform(-0.4, 0.4), 0.3, rng.uniform(-0.4, 0.4)),
               (rng.uniform(-0.6, 0.6), rng.uniform(0.5, 1.0), rng.uniform(-0.6, 0.6)), 0.009, 4, "rebar")
    p.solid((0, 0.3, 0), (1.3, 0.6, 1.2))
    return p


def piece_beam_fallen():
    """A steel I-beam fallen against a wall (origin on the wall frame)."""
    p = P("beam_fallen", "wall_item")
    L, ang = 2.3, 42.0
    c = (0.0, math.sin(math.radians(ang)) * L / 2, T + math.cos(math.radians(ang)) * L / 2)
    for off, size in (((0, 0.08, 0), (0.18, 0.02, L)), ((0, -0.08, 0), (0.18, 0.02, L)), ((0, 0, 0), (0.02, 0.16, L))):
        a = math.radians(ang)
        oc = (c[0] + off[0], c[1] + off[1] * math.cos(a), c[2] - off[1] * math.sin(a))
        p.rbox(oc, size, (ang, 0, 0), "rebar")
    p.solid((0, 0.25, T + 1.45), (0.25, 0.5, 0.6))
    return p


def piece_papers():
    p = P("papers", "decal")
    rng = random.Random(6)
    for k in range(6):
        x, z, a = rng.uniform(-0.4, 0.4), rng.uniform(-0.35, 0.35), rng.uniform(0, math.tau)
        hw, hd = 0.105, 0.148
        pts = []
        for (u, v) in ((-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)):
            pts.append((x + u * math.cos(a) - v * math.sin(a), 0.004 + k * 0.001, z + u * math.sin(a) + v * math.cos(a)))
        p.quad(pts[0], pts[1], pts[2], pts[3], "paper", (0, 1, 0))
    return p


# =========================================================================== doors

def piece_door_leaf():
    """Steel swing door for a 1.4 m doorway. Origin on the hinge line, leaf along +x."""
    p = P("door_leaf", "dynamic")
    w, h, d = 1.38, 2.18, 0.025
    p.quad((0, h, d), (w, h, d), (w, 0, d), (0, 0, d), "door", (0, 0, 1))
    p.quad((w, h, -d), (0, h, -d), (0, 0, -d), (w, 0, -d), "door", (0, 0, -1))
    e = p.new_island()
    p.quad((0, h, -d), (w, h, -d), (w, h, d), (0, h, d), "gunmetal", (0, 1, 0), e)
    p.quad((w, h, d), (w, h, -d), (w, 0, -d), (w, 0, d), "gunmetal", (1, 0, 0), e)
    p.quad((0, h, -d), (0, h, d), (0, 0, d), (0, 0, -d), "gunmetal", (-1, 0, 0), e)
    for sz in (-1, 1):
        z = sz * (d + 0.02)
        p.box((w - 0.12, 1.0, z), (0.03, 0.08, 0.03), "yellow")
        p.box((w - 0.18, 1.0, sz * (d + 0.045)), (0.14, 0.025, 0.025), "yellow")
        for y in (0.3, 1.9):
            p.box((0.02, y, sz * (d + 0.005)), (0.04, 0.12, 0.01), "gunmetal")
    p.solid((w / 2, h / 2, 0), (w, h, 2 * d))
    return p


# =========================================================================== containers

def container(name, size, body_cell, label=None, trim="gunmetal"):
    """Body + lid. Body origin floor centre; lid hinge at the back top edge."""
    w, h, d = size
    body = P(name)
    body.box((0, h / 2, 0), (w, h, d), body_cell, skip=("bottom",))
    for sx in (-1, 1):
        for sz in (-1, 1):
            body.box((sx * (w / 2 - 0.02), h / 2, sz * (d / 2 - 0.02)), (0.045, h + 0.004, 0.045), trim, skip=("bottom", "top"))
    if label:
        body.quad((-0.09, h * 0.75, d / 2 + 0.002), (0.09, h * 0.75, d / 2 + 0.002), (0.09, h * 0.25, d / 2 + 0.002),
                  (-0.09, h * 0.25, d / 2 + 0.002), label, (0, 0, 1))
    body.solid((0, h / 2, 0), (w, h, d))
    body.anchors["lid"] = (0, h, -d / 2)
    lid = P(name + "_lid", "dynamic")
    lh = 0.06
    lid.box((0, lh / 2, d / 2 + 0.005), (w + 0.02, lh, d + 0.02), body_cell, skip=())
    lid.box((0, -0.03, d + 0.02), (0.08, 0.07, 0.025), "yellow")
    return [lambda: body, lambda: lid]


# =========================================================================== loot items

def item(name, build):
    def fn():
        p = P(name, "item")
        build(p)
        return p
    return fn


def _can(p):
    label_tube(p, (0, 0.004, 0), (0, 0.106, 0), 0.037, 8, "tin", "labels:1", "tin")


def _bottle(p):
    p.tube((0, 0, 0), (0, 0.16, 0), 0.04, 8, "plastic", caps=True)
    p.tube((0, 0.16, 0), (0, 0.2, 0), 0.04, 8, "plastic", r2=0.016)
    p.tube((0, 0.2, 0), (0, 0.225, 0), 0.017, 6, "red", caps=True)


def _filter(p):
    label_tube(p, (0, 0.004, 0), (0, 0.076, 0), 0.055, 10, "armory", "labels:3", "tin")
    p.tube((0, 0.08, 0), (0, 0.105, 0), 0.025, 8, "tin", caps=True)


def _bandage(p):
    p.tube((0, 0, 0), (0, 0.07, 0), 0.033, 8, "linen", caps=True)


def _pills(p):
    p.tube((0, 0, 0), (0, 0.055, 0), 0.022, 6, "plastic", caps=True)
    p.tube((0, 0.055, 0), (0, 0.072, 0), 0.024, 6, "enamel", caps=True)


def _battery(p):
    p.box((0, 0.045, 0), (0.05, 0.09, 0.05), "labels:2", skip=("bottom",))
    p.tube((0.012, 0.09, 0), (0.012, 0.1, 0), 0.006, 4, "tin", caps=True)
    p.tube((-0.012, 0.09, 0), (-0.012, 0.1, 0), 0.006, 4, "tin", caps=True)


def _fuel(p):
    p.box((0, 0.2, 0), (0.33, 0.4, 0.15), "red", skip=("bottom",))
    p.tube((-0.1, 0.42, 0), (0.06, 0.42, 0), 0.015, 5, "red")
    p.tube((0.11, 0.4, 0), (0.15, 0.46, 0), 0.02, 6, "tin", caps=True)


def _scrap(p):
    rng = random.Random(2)
    for k in range(4):
        p.tube((rng.uniform(-0.12, 0.12), 0.01 + k * 0.012, -0.12), (rng.uniform(-0.12, 0.12), 0.01 + k * 0.012, 0.12), 0.008, 4, "rebar")
    p.rbox((0.02, 0.04, 0.0), (0.16, 0.006, 0.12), (8, 25, 4), "tin")
    p.rbox((-0.04, 0.055, 0.03), (0.1, 0.006, 0.09), (-6, 70, 10), "rebar")


def _parts(p):
    p.box((0, 0.06, 0), (0.2, 0.12, 0.15), "cardboard", skip=("bottom",))
    for k, c in enumerate(("red", "plastic", "gunmetal")):
        p.tube((-0.05 + k * 0.05, 0.11, 0.0), (-0.07 + k * 0.06, 0.18, 0.03), 0.006, 4, c)


def _ammo(p):
    p.box((0, 0.055, 0), (0.2, 0.11, 0.09), "armory", skip=("bottom",))
    p.box((0, 0.118, 0), (0.08, 0.015, 0.02), "gunmetal")


def _card(index):
    def build(p):
        p.box((0, 0.002, 0), (0.086, 0.004, 0.054), "plastic", face_cells={"top": f"cards:{index}"}, skip=("bottom",))
    return build


def _logbook(p):
    p.box((0, 0.0175, 0), (0.21, 0.035, 0.28), "paper", face_cells={"top": "cards:3"}, skip=("bottom",))
    p.box((-0.104, 0.0175, 0), (0.006, 0.037, 0.282), "cards:3", skip=("bottom",))


def _medkit(p):
    p.box((0, 0.045, 0), (0.26, 0.09, 0.18), "enamel", face_cells={"top": "labels:0"}, skip=("bottom",))


ITEMS = [
    item("can_food", _can), item("water_bottle", _bottle), item("filter_cartridge", _filter),
    item("bandage", _bandage), item("pills", _pills), item("battery", _battery), item("fuel_can", _fuel),
    item("scrap", _scrap), item("parts", _parts), item("ammo_box", _ammo), item("keycard_red", _card(0)),
    item("keycard_blue", _card(1)), item("keycard_green", _card(2)), item("logbook", _logbook),
    item("medkit", _medkit),
]

PIECES = [
    piece_cot, piece_med_cabinet, piece_iv_stand, piece_med_cart, piece_weapon_rack, piece_ammo_crate,
    piece_rubble_doorway, piece_rubble_small, piece_rubble_heap, piece_beam_fallen, piece_papers,
    piece_door_leaf,
    *container("footlocker", (0.8, 0.36, 0.42), "armory"),
    *container("cache_crate", (0.7, 0.42, 0.45), "armory", trim="gunmetal"),
    *container("medbox", (0.5, 0.28, 0.32), "enamel", label="labels:0"),
    *container("strongbox", (0.6, 0.38, 0.42), "gunmetal", trim="armory"),
    *ITEMS,
]


if __name__ == "__main__":
    a = sys.argv[1:]
    if "--" in a:
        a = a[a.index("--") + 1:]
    KIT.main(a, PIECES)
