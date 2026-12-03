"""First-person arms: the right and left forearm, hand and fingers, skinned to a small
skeleton so the game can pose them (grip, point, pinch, reach...), and the wristwatch on the
left wrist with a dosimeter badge on a second strap.

    python3 tools/blender/kit_body.py            # atlas + arms
    python3 tools/blender/kit_body.py arms

Writes assets/kit/body/: kit_body_{clean,rusted,water}.png (8 x 8 cells of 128 px; only
the clean one is used), body_arms.glb (two armatures, rig_r and rig_l, each with its arm
mesh) and body_kit.json (atlas grid, bone list, watch and badge placement).

Arm space (Godot axes): elbow at the origin, the arm points along -z with the palm down
(-y), so the back of the hand faces +y. The right hand's thumb is on -x; the left arm is
the mirror image (thumb on +x). About 1.2k triangles per arm.
"""
import json
import math
import os
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import items_materials as IM  # noqa: E402
import kitlib  # noqa: E402
import pslib  # noqa: E402
from bunker_materials import grime  # noqa: E402
from derelict_materials import _hex, _rust  # noqa: E402
from kitlib import P, B, vadd, vsub, vmul, vnorm, vcross, vlen  # noqa: E402


# =========================================================================== materials

def skin(nb, r, size):
    """Weathered skin: an even, slightly sallow tone with soft dirt (kept low-contrast, as
    the hands are seen close up and big blotches would read as blocks)."""
    vec, w = nb.torus(*size)
    n, _ = nb.noise(vec, w, 4.0, detail=3.0)
    col = nb.ramp(n, [(0.2, "#8e6a55"), (0.8, "#9c7660")])
    blot, _ = nb.noise(*nb.offset(vec, w, 3.0), 1.5, detail=2.0)
    col = nb.mix(nb.mul(nb.smooth(0.6, 0.85, blot), 0.2), col, "#6e5242")
    return grime(nb, vec, w, col, 0.12, colour="#4a3a2c")


def jacket(nb, r, size):
    vec, w = nb.torus(*size)
    n, _ = nb.noise(vec, w, 5.0, detail=4.0)
    col = nb.ramp(n, [(0.3, "#3a3d27"), (0.7, "#4a4e31")])
    col = nb.mix(nb.mul(nb.stripes(nb.u, 50, 0.3), 0.18), col, "#2b2d1c")
    stain, _ = nb.noise(*nb.offset(vec, w, 4.0), 1.5, detail=4.0)
    col = nb.mix(nb.remap(stain, 0.55, 0.8, 0.0, 0.45), col, "#25241a")
    return grime(nb, vec, w, col, 0.35, colour="#2a2619")


def cuff(nb, r, size):
    vec, w = nb.torus(*size)
    n, _ = nb.noise(vec, w, 8.0, detail=3.0)
    col = nb.ramp(n, [(0.3, "#2c2e1f"), (0.7, "#383b28")])
    col = nb.mix(nb.mul(nb.stripes(nb.u, 36, 0.5), 0.3), col, "#1f2016")
    return grime(nb, vec, w, col, 0.3)


def strap(nb, r, size):
    vec, w = nb.torus(*size)
    n, _ = nb.noise(vec, w, 7.0, detail=3.0)
    col = nb.ramp(n, [(0.3, "#2a2218"), (0.7, "#3a2f20")])
    col = nb.mix(nb.mul(nb.stripes(nb.v, 3, 0.08), 0.5), col, "#14100b")
    return grime(nb, vec, w, col, 0.2)


def _canvas(px, colour):
    yy, xx = np.mgrid[0:px, 0:px].astype(np.float32) / (px - 1)
    return np.tile(_hex(colour), (px, px, 1)), xx, yy


def watch_face(r, px):
    """Dial seen from above: 12 at the top. Cream face, bold black hour bars (a double bar
    at 12), minute dots, black rim, the day window frame at 3 o'clock."""
    img, xx, yy = _canvas(px, "#0d0d0c")
    dx, dy = xx - 0.5, yy - 0.5
    rr = np.hypot(dx, dy)
    ang = np.arctan2(dx, -dy)                      # 0 at 12, clockwise
    img[rr < 0.47] = _hex("#d8d0b6")
    for h in range(12):
        a = h / 12 * math.tau
        d = np.abs(((ang - a + math.pi) % math.tau) - math.pi)
        width = 0.07 if h % 3 == 0 else 0.045
        if h == 0:   # double bar at 12
            bar = (dy < -0.3) & (dy > -0.44) & (np.abs(np.abs(dx) - 0.028) < 0.017)
        else:
            bar = (rr > 0.33) & (rr < 0.44) & (d * rr < width * 0.5)
        if h == 3:
            continue
        img[bar] = _hex("#151413")
    for m in range(60):
        a = m / 60 * math.tau
        cx, cy = 0.5 + 0.415 * math.sin(a), 0.5 - 0.415 * math.cos(a)
        img[(xx - cx) ** 2 + (yy - cy) ** 2 < 0.012 ** 2] = _hex("#2a2824")
    # day window at 3 o'clock
    img[(np.abs(dx - 0.29) < 0.085) & (np.abs(dy) < 0.06)] = _hex("#1a1917")
    img[(np.abs(dx - 0.29) < 0.07) & (np.abs(dy) < 0.045)] = _hex("#ece6d6")
    img[(rr > 0.47) & (rr < 0.5)] = _hex("#77766f")
    return img


def badge(r, px):
    """Dosimeter film badge housing: grey plastic, dark rim, a round window (the film shows
    through it; the game tints the film separately) and a little hazard trefoil."""
    img, xx, yy = _canvas(px, "#7f8278")
    img[(xx < 0.06) | (xx > 0.94) | (yy < 0.06) | (yy > 0.94)] = _hex("#3b3d37")
    img[((xx - 0.5) ** 2 + (yy - 0.42) ** 2) < 0.26 ** 2] = _hex("#2b2c28")
    img[(np.abs(xx - 0.5) < 0.18) & (np.abs(yy - 0.84) < 0.05)] = _hex("#b39a2a")
    return _rust(img, r, px, 31)


CELLS = {
    "skin":       (0, 0, (0.3, 0.3), "tile", False, skin),
    "jacket":     (1, 0, (0.3, 0.3), "tile", False, jacket),
    "cuff":       (2, 0, (0.2, 0.2), "tile", False, cuff),
    "strap":      (3, 0, (0.2, 0.2), "tile", False, strap),
    "steel":      (4, 0, (0.2, 0.2), "tile", True, IM.steel),
    "plastic":    (5, 0, (0.2, 0.2), "tile", False, IM.black_plastic),
    "watch_face": (6, 0, (1.0, 1.0), "fill", False, None),
    "badge":      (7, 0, (1.0, 1.0), "fill", False, None),
}
# Instrument faces get finer texels than the world (they have to be read): the game divides
# their density by this.
FINE = {"watch_face": 10.0, "badge": 5.0}
KIT = kitlib.Kit("body", CELLS, drawn={"watch_face": lambda r, px: watch_face(r, px), "badge": badge}, grid=8)


# =========================================================================== geometry

class Arm(P):
    """A P that also records bone weights per vertex (index = creation order)."""

    def __init__(self, name):
        super().__init__(KIT, name, "arm")
        self.weights = []     # per vertex: {bone: weight}

    def weigh_since(self, mark, fn):
        verts = list(self.bm.verts)
        while len(self.weights) < len(verts):
            self.weights.append(None)
        for i in range(mark, len(verts)):
            self.weights[i] = fn(kitlib.G(verts[i].co))


def chain_weights(chain, blend=0.18):
    """Weights along a chain of bones [(name, head, tail)]: the closest segment, blended
    with its neighbour near the joint (blend = fraction of the segment)."""
    def fn(p):
        best = None
        for i, (name, h, t) in enumerate(chain):
            d = vsub(t, h)
            L2 = max(d[0] ** 2 + d[1] ** 2 + d[2] ** 2, 1e-9)
            s = ((p[0] - h[0]) * d[0] + (p[1] - h[1]) * d[1] + (p[2] - h[2]) * d[2]) / L2
            sc = min(max(s, 0.0), 1.0)
            q = vadd(h, vmul(d, sc))
            dist = vlen(vsub(p, q))
            if best is None or dist < best[0] - 1e-6:
                best = (dist, i, s)
        _, i, s = best
        w = {chain[i][0]: 1.0}
        if s < blend and i > 0:
            a = 0.5 + 0.5 * max(s, -blend) / blend
            w = {chain[i][0]: a, chain[i - 1][0]: 1.0 - a}
        elif s > 1.0 - blend and i < len(chain) - 1:
            a = 0.5 + 0.5 * (1.0 - min(s, 1.0 + blend)) / blend
            w = {chain[i][0]: a, chain[i + 1][0]: 1.0 - a}
        return w
    return fn


def loft(p, sections, cell, sides=10, caps=(False, False), tip=None, square=1.0, wobble=None):
    """Rings along a path. sections: [(centre, axis, half_w, half_h)], axis = unit direction
    the path runs. Cross-sections are superellipses (square < 1 gets boxier). tip: close the
    far end with a point this far beyond the last ring. One UV island: u round, v along."""
    island = p.new_island()
    rings = []
    along = [0.0]
    for k, (c, ax, hw, hh) in enumerate(sections):
        right = vcross(ax, (0, 1, 0))
        if vlen(right) < 1e-3:
            right = (1, 0, 0)
        right = vnorm(right)
        up = vnorm(vcross(right, ax))
        ring = []
        for i in range(sides):
            a = math.tau * i / sides
            ca, sa = math.cos(a), math.sin(a)
            x = math.copysign(abs(ca) ** square, ca) * hw
            y = math.copysign(abs(sa) ** square, sa) * hh
            if wobble:
                f = 1.0 + wobble(k, a)
                x, y = x * f, y * f
            pos = vadd(c, vadd(vmul(right, x), vmul(up, y)))
            nrm = vnorm(vadd(vmul(right, ca / max(hw, 1e-4)), vmul(up, sa / max(hh, 1e-4))))
            ring.append((p.bm.verts.new(B(pos)), nrm))
        rings.append(ring)
        if k > 0:
            along.append(along[-1] + vlen(vsub(c, sections[k - 1][0])))
    circ = math.tau * max(max(s[2], s[3]) for s in sections)
    for k in range(len(rings) - 1):
        for i in range(sides):
            j = (i + 1) % sides
            u0, u1 = circ * i / sides, circ * (i + 1) / sides
            mid = vnorm(vadd(rings[k][i][1], rings[k][j][1]))
            p._face([rings[k][i][0], rings[k][j][0], rings[k + 1][j][0], rings[k + 1][i][0]],
                    [(u0, along[k]), (u1, along[k]), (u1, along[k + 1]), (u0, along[k + 1])], cell, island, mid, True)
    if tip is not None:
        c, ax = sections[-1][0], sections[-1][1]
        pole = p.bm.verts.new(B(vadd(c, vmul(ax, tip))))
        for i in range(sides):
            j = (i + 1) % sides
            u0, u1 = circ * i / sides, circ * (i + 1) / sides
            mid = vnorm(vadd(vadd(rings[-1][i][1], rings[-1][j][1]), vmul(ax, 1.2)))
            p._face([rings[-1][i][0], rings[-1][j][0], pole], [(u0, along[-1]), (u1, along[-1]), ((u0 + u1) / 2, along[-1] + tip)],
                    cell, island, mid, True)
    for end, on in ((0, caps[0]), (-1, caps[1])):
        if on:
            ax = sections[end][1]
            d = vmul(ax, -1) if end == 0 else ax
            cap = p.new_island()
            uvs = [(0.05 + 0.04 * math.cos(math.tau * i / sides), 0.05 + 0.04 * math.sin(math.tau * i / sides)) for i in range(sides)]
            p._face([v for v, _ in rings[end]], uvs, cell, cap, d)
    return rings


def disc(p, c, r, sides, cell, uv_map):
    """A flat disc facing +y with planar UVs from uv_map(x, z) (metres)."""
    island = p.new_island()
    pts = [(c[0] + r * math.cos(math.tau * i / sides), c[1], c[2] + r * math.sin(math.tau * i / sides)) for i in range(sides)]
    vs = [p.bm.verts.new(B(q)) for q in pts]
    p._face(vs, [uv_map(q[0] - c[0], q[2] - c[2]) for q in pts], cell, island, (0, 1, 0))


# Bones (right arm; the left mirrors x). name: (head, tail, parent)
FINGERS = {
    #          knuckle base            direction            lengths                 radii (base, tip)
    "index":  ((-0.026, 0.004, -0.352), (-0.07, -0.02, -1.0), (0.043, 0.026, 0.021), (0.0094, 0.0076)),
    "middle": ((-0.007, 0.005, -0.358), (0.0, -0.02, -1.0), (0.047, 0.029, 0.022), (0.0097, 0.0079)),
    "ring":   ((0.012, 0.004, -0.354), (0.06, -0.02, -1.0), (0.044, 0.027, 0.021), (0.0092, 0.0075)),
    "pinky":  ((0.029, 0.001, -0.344), (0.15, -0.03, -1.0), (0.034, 0.021, 0.018), (0.0081, 0.0067)),
}
THUMB_BASE = (-0.02, -0.006, -0.27)
THUMB_KNUCKLE = (-0.043, -0.012, -0.305)
THUMB_DIR = vnorm((-0.42, -0.2, -0.88))
THUMB_LEN = (0.034, 0.027)
WRIST_Z = -0.262
WATCH_Z = -0.232


def bone_list(sx):
    m = lambda q: (q[0] * sx, q[1], q[2])  # noqa: E731
    bones = [("forearm", m((0, 0, 0)), m((0, 0.004, WRIST_Z)), None),
             ("hand", m((0, 0.004, WRIST_Z)), m((-0.007, 0.005, -0.352)), "forearm")]
    tb = THUMB_KNUCKLE
    t2 = vadd(tb, vmul(THUMB_DIR, THUMB_LEN[0]))
    t3 = vadd(t2, vmul(THUMB_DIR, THUMB_LEN[1] + 0.012))
    bones += [("thumb_1", m(THUMB_BASE), m(tb), "hand"), ("thumb_2", m(tb), m(t2), "thumb_1"),
              ("thumb_3", m(t2), m(t3), "thumb_2")]
    for f, (base, d, lens, _) in FINGERS.items():
        d = vnorm(d)
        j1 = vadd(base, vmul(d, lens[0]))
        j2 = vadd(j1, vmul(d, lens[1]))
        tip = vadd(j2, vmul(d, lens[2]))
        bones += [(f + "_1", m(base), m(j1), "hand"), (f + "_2", m(j1), m(j2), f + "_1"),
                  (f + "_3", m(j2), m(tip), f + "_2")]
    return bones


def build_arm(side):
    sx = 1.0 if side == "r" else -1.0
    m = lambda q: (q[0] * sx, q[1], q[2])  # noqa: E731
    p = Arm("arm_" + side)
    bones = {b[0]: b for b in bone_list(sx)}
    seg = lambda n: (n, bones[n][1], bones[n][2])  # noqa: E731
    Z = (0, 0, -1)

    # Sleeve (with a few creases), cuff, bare wrist.
    mk = p.mark()
    crease = lambda k, a: 0.04 * math.sin(a * 5 + k * 1.7) * (1 if 0 < k < 4 else 0)  # noqa: E731
    loft(p, [(m((0, 0.0, 0.1)), Z, 0.053, 0.047), (m((0, 0.0, 0.0)), Z, 0.052, 0.046),
             (m((0, 0.001, -0.06)), Z, 0.05, 0.045), (m((0, 0.002, -0.11)), Z, 0.048, 0.043),
             (m((0, 0.002, -0.14)), Z, 0.047, 0.042)], "jacket", sides=12, wobble=crease)
    loft(p, [(m((0, 0.002, -0.128)), Z, 0.05, 0.045), (m((0, 0.002, -0.17)), Z, 0.048, 0.043)],
         "cuff", sides=12, caps=(False, True))
    p.weigh_since(mk, lambda q: {"forearm": 1.0})
    mk = p.mark()
    loft(p, [(m((0, 0.0, -0.15)), Z, 0.033, 0.026), (m((0, 0.001, -0.2)), Z, 0.031, 0.022),
             (m((0, 0.003, -0.24)), Z, 0.027, 0.018), (m((0, 0.004, WRIST_Z)), Z, 0.028, 0.0175)],
         "skin", sides=10)
    p.weigh_since(mk, chain_weights([seg("forearm"), seg("hand")], 0.08))

    # Palm: a flattened, boxy loft from the wrist to the knuckles.
    mk = p.mark()
    loft(p, [(m((0.0, 0.004, -0.255)), Z, 0.03, 0.018), (m((-0.002, 0.004, -0.28)), Z, 0.037, 0.0165),
             (m((-0.003, 0.004, -0.315)), Z, 0.041, 0.0155), (m((-0.002, 0.005, -0.345)), Z, 0.043, 0.0135),
             (m((-0.002, 0.005, -0.36)), Z, 0.04, 0.011)], "skin", sides=12, square=0.55, caps=(False, True))
    p.weigh_since(mk, chain_weights([seg("forearm"), seg("hand")], 0.12))

    # Fingers: one loft each, rings bunched round the joints so they bend cleanly.
    for f, (base, d, lens, (r0, r1)) in FINGERS.items():
        d = vnorm(m(d))
        b = m(base)
        L = sum(lens)
        stops = [-0.01, 0.0, lens[0] - 0.006, lens[0] + 0.004, lens[0] + lens[1] - 0.005,
                 lens[0] + lens[1] + 0.004, L - 0.004]
        secs = []
        for s in stops:
            t = max(s, 0) / L
            rad = r0 + (r1 - r0) * t
            knuckle = 1.08 if abs(s - lens[0]) < 0.007 or abs(s - lens[0] - lens[1]) < 0.007 else 1.0
            secs.append((vadd(b, vmul(d, s)), d, rad * knuckle, rad * 0.88 * knuckle))
        mk = p.mark()
        loft(p, secs, "skin", sides=8, tip=r1 * 0.9)
        p.weigh_since(mk, chain_weights([seg("hand"), seg(f + "_1"), seg(f + "_2"), seg(f + "_3")], 0.2))

    # Thumb.
    td = vnorm(m(THUMB_DIR))
    tb = m(THUMB_KNUCKLE)
    secs = [(m(THUMB_BASE), vnorm(vsub(tb, m(THUMB_BASE))), 0.014, 0.012)]
    for s, rad in ((0.0, 0.0125), (THUMB_LEN[0] - 0.006, 0.0115), (THUMB_LEN[0] + 0.004, 0.0118),
                   (THUMB_LEN[0] + THUMB_LEN[1] - 0.004, 0.0098)):
        secs.append((vadd(tb, vmul(td, s)), td, rad, rad * 0.85))
    mk = p.mark()
    loft(p, secs, "skin", sides=8, tip=0.009)
    p.weigh_since(mk, chain_weights([seg("hand"), seg("thumb_1"), seg("thumb_2"), seg("thumb_3")], 0.2))

    extras = {}
    if side == "l":
        # Wristwatch: strap round the wrist, steel case, dial (12 o'clock towards the
        # little-finger side, -x here), crown at 3; the dosimeter badge on its own strap
        # further up the forearm.
        mk = p.mark()
        z = WATCH_Z
        loft(p, [(m((0, 0.003, z + 0.009)), Z, 0.0305, 0.0215), (m((0, 0.003, z - 0.009)), Z, 0.0295, 0.0205)],
             "strap", sides=12)
        fy = 0.0215 + 0.003
        p.lathe([(0, fy), (0.0185, fy), (0.0195, fy + 0.006), (0.0195, fy + 0.008), (0.0168, fy + 0.0095)], 14,
                ["steel", "steel", "steel", "steel"], c=(0.0, 0.0, z))
        disc(p, (0.0, fy + 0.0095, z), 0.0168, 16, "watch_face", lambda x, zz: (-zz, x))
        p.tube((0.0, fy + 0.005, z - 0.019), (0.0, fy + 0.005, z - 0.0235), 0.0024, 6, "steel", caps=True)
        bz = -0.198
        loft(p, [(m((0, 0.002, bz + 0.006)), Z, 0.0325, 0.0242), (m((0, 0.002, bz - 0.006)), Z, 0.0322, 0.0238)],
             "strap", sides=12)
        by = 0.0245
        p.box((0.0, by + 0.003, bz), (0.024, 0.006, 0.017), "plastic", face_cells={"top": "badge"})
        p.weigh_since(mk, lambda q: {"forearm": 1.0})
        extras = {"watch_centre": [0.0, round(fy + 0.0097, 5), z], "watch_radius": 0.0168,
                  "badge_window": [0.0, round(by + 0.0062, 5), round(bz + 0.0014, 5)], "badge_window_radius": 0.0044}
    return p, bones, extras


# =========================================================================== export

def make_rig(name, bones):
    data = bpy.data.armatures.new(name)
    rig = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for bname, head, tail, parent in bones.values():
        eb = data.edit_bones.new(bname)
        eb.head = B(head)
        eb.tail = B(tail)
        eb.roll = 0.0
    for bname, _, _, parent in bones.values():
        if parent:
            data.edit_bones[bname].parent = data.edit_bones[parent]
            data.edit_bones[bname].use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def build_arms():
    pslib.reset_scene()
    mats = kitlib.make_materials()
    built = []
    for side in ("r", "l"):
        p, bones, extras = build_arm(side)
        weights = p.weights
        obj = kitlib.to_object(KIT, p, mats)
        built.append((side, obj, bones, extras, weights))
    kitlib.bake_ao([b[1] for b in built])
    meta = {"cell_px": KIT.cell_px, "gutter_px": KIT.gutter, "fine": [], "arms": {}}
    for name, k in FINE.items():
        cx, cy = CELLS[name][0], CELLS[name][1]
        meta["fine"].append({"rect": [cx * KIT.cell_px, cy * KIT.cell_px, (cx + 1) * KIT.cell_px, (cy + 1) * KIT.cell_px], "k": k})
    objs = []
    for side, obj, bones, extras, weights in built:
        rig = make_rig("rig_" + side, bones)
        groups = {b: obj.vertex_groups.new(name=b) for b in bones}
        for i, w in enumerate(weights):
            if w is None:
                w = {"forearm": 1.0}
            total = sum(w.values())
            for b, v in w.items():
                groups[b].add([i], v / total, "REPLACE")
        obj.parent = rig
        mod = obj.modifiers.new("Armature", "ARMATURE")
        mod.object = rig
        objs += [rig, obj]
        tris = sum(len(poly.vertices) - 2 for poly in obj.data.polygons)
        print(f"  arm_{side}: {tris} tris, {len(bones)} bones")
        meta["arms"][side] = {"tris": tris, "bones": list(bones.keys()), **extras}
    for o in bpy.context.scene.objects:
        o.select_set(o in objs)
    os.makedirs(KIT.out, exist_ok=True)
    path = os.path.join(KIT.out, "body_arms.glb")
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_texcoords=True, export_normals=True, export_materials="EXPORT", export_skins=True,
        export_vertex_color="NONE", export_animations=False, export_cameras=False, export_lights=False)
    with open(os.path.join(KIT.out, "body_kit.json"), "w") as fh:
        json.dump(meta, fh, indent=1)
    print("arms ->", path)


if __name__ == "__main__":
    a = sys.argv[1:]
    if "--" in a:
        a = a[a.index("--") + 1:]
    if not a or "atlas" in a:
        KIT.build_atlas()
    if not a or "arms" in a:
        build_arms()
