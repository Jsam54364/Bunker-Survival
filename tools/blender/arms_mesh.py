"""The first-person arm's skin: a low quad cage (forearm, palm, four fingers and a thumb,
all one connected surface) smoothed by one level of Catmull-Clark subdivision, then a
rolled shirt sleeve round the elbow. Weights come from which part of the cage each face
grew from, blended across the joints.

Right arm, Godot axes: the elbow at the origin, the hand along -z, palm down (the back of
the hand faces +y), the thumb on -x. The left arm is its mirror image (kit_body.py).
"""
import math

import bmesh
import bpy

from kitlib import B, G, vadd, vsub, vmul, vnorm, vcross, vlen

WRIST_Z = -0.255
WATCH_Z = -0.228

#          knuckle (MCP) centre        direction               lengths (prox, mid, dist)  half width base, tip
FINGERS = {
    "index":  ((-0.0272, 0.002, -0.343), (-0.10, -0.035, -1.0), (0.042, 0.025, 0.021), 0.0092, 0.0074),
    "middle": ((-0.0085, 0.003, -0.349), (-0.012, -0.035, -1.0), (0.046, 0.028, 0.022), 0.0095, 0.0076),
    "ring":   ((0.0102, 0.002, -0.345), (0.08, -0.035, -1.0), (0.043, 0.027, 0.021), 0.0089, 0.0072),
    "pinky":  ((0.0278, -0.001, -0.334), (0.19, -0.045, -1.0), (0.034, 0.021, 0.019), 0.0078, 0.0063),
}
ORDER = ("index", "middle", "ring", "pinky")
# Thumb: the socket on the palm's side, then the joints. Pronated so the nail faces out.
THUMB_CMC = (-0.028, -0.008, -0.262)
THUMB_MCP = (-0.054, -0.024, -0.300)
THUMB_IP = (-0.066, -0.033, -0.330)
THUMB_TIP = (-0.073, -0.037, -0.356)
THUMB_ROLL = -0.75          # radians about its own axis: the nail turns out towards -x
CAGE = 1.075                # the subdivided surface sits ~7 % inside the cage

PART_FOREARM, PART_PALM, PART_THUMB = 0, 1, 6
PART_FINGER = {f: 2 + i for i, f in enumerate(ORDER)}
PART_SLEEVE = 7


def finger_joints(name, sx=1.0):
    base, d, lens, _, _ = FINGERS[name]
    d = vnorm(d)
    j = [base]
    for L in lens:
        j.append(vadd(j[-1], vmul(d, L)))
    return [(p[0] * sx, p[1], p[2]) for p in j]


def bone_list(sx):
    """{name: (name, head, tail, parent)} in arm space (sx = -1 mirrors for the left arm)."""
    m = lambda q: (q[0] * sx, q[1], q[2])  # noqa: E731
    mid = FINGERS["middle"][0]
    bones = [("forearm", m((0, 0, 0)), m((0, 0.003, WRIST_Z)), None),
             ("hand", m((0, 0.003, WRIST_Z)), m((mid[0], mid[1], mid[2])), "forearm"),
             ("thumb_1", m(THUMB_CMC), m(THUMB_MCP), "hand"),
             ("thumb_2", m(THUMB_MCP), m(THUMB_IP), "thumb_1"),
             ("thumb_3", m(THUMB_IP), m(THUMB_TIP), "thumb_2")]
    for f in ORDER:
        j = finger_joints(f, sx)
        bones += [(f + "_1", j[0], j[1], "hand"), (f + "_2", j[1], j[2], f + "_1"), (f + "_3", j[2], j[3], f + "_2")]
    return {b[0]: b for b in bones}


def chains(bones):
    seg = lambda n: (n, bones[n][1], bones[n][2])  # noqa: E731
    out = {PART_FOREARM: ([seg("forearm"), seg("hand")], 0.06),
           PART_PALM: ([seg("forearm"), seg("hand")], 0.2),
           PART_THUMB: ([seg("hand"), seg("thumb_1"), seg("thumb_2"), seg("thumb_3")], 0.22),
           PART_SLEEVE: ([seg("forearm")], 0.1)}
    for f, k in PART_FINGER.items():
        out[k] = ([seg("hand"), seg(f + "_1"), seg(f + "_2"), seg(f + "_3")], 0.24)
    return out


def chain_weights(chain, blend, p):
    """Weights along a chain of bones [(name, head, tail)]: the closest segment, blended
    with its neighbour near the joint (blend = fraction of the segment)."""
    best = None
    for i, (name, h, t) in enumerate(chain):
        d = vsub(t, h)
        L2 = max(d[0] ** 2 + d[1] ** 2 + d[2] ** 2, 1e-9)
        s = ((p[0] - h[0]) * d[0] + (p[1] - h[1]) * d[1] + (p[2] - h[2]) * d[2]) / L2
        q = vadd(h, vmul(d, min(max(s, 0.0), 1.0)))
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


# =========================================================================== cage

class Cage:
    def __init__(self):
        self.bm = bmesh.new()
        self.part = self.bm.faces.layers.int.new("part")

    def ring(self, pts):
        return [self.bm.verts.new(B(p)) for p in pts]

    def face(self, vs, part):
        f = self.bm.faces.new(vs)
        f[self.part] = part
        f.smooth = True
        return f

    def bridge(self, a, b, part, skip=()):
        n = len(a)
        for i in range(n):
            if i in skip:
                continue
            j = (i + 1) % n
            self.face([a[i], a[j], b[j], b[i]], part)


def oval(c, hw, hh, n=10, bulge=None):
    """n points round an ellipse in the xy plane, starting top-left and going over the top
    to the right, then back along the bottom (the palm rings' order)."""
    pts = []
    for j in range(n):
        a = math.radians(162 - 36 * j) if n == 10 else math.tau * (0.45 - j / n)
        f = 1.0 + (bulge(a) if bulge else 0.0)
        pts.append((c[0] + math.cos(a) * hw * f, c[1] + math.sin(a) * hh * f, c[2]))
    return pts


def palm_ring(xs, zs, top, bottom, arch=0.0, cup=0.0):
    """Five points along the back (x from the thumb side to the little finger), then five
    back along the palm side. top/bottom: y of the back and palm at the centre line."""
    hw = max(abs(xs[0]), abs(xs[-1]))
    pts = []
    for x, z in zip(xs, zs):
        e = 1.0 - (x / hw) ** 2
        pts.append((x, top - arch * (1.0 - e), z))
    for x, z in zip(reversed(xs), reversed(zs)):
        e = 1.0 - (x / hw) ** 2
        pts.append((x, bottom + cup * e, z))
    return pts


def frame(d, up=(0.0, 1.0, 0.0), roll=0.0):
    side = vnorm(vcross(d, up))
    u = vnorm(vcross(side, d))
    if roll:
        c, s = math.cos(roll), math.sin(roll)
        side, u = vadd(vmul(side, c), vmul(u, s)), vadd(vmul(u, c), vmul(side, -s))
    return side, u


def quad_ring(c, side, u, w, h, lift=0.0, pad=0.0):
    """Top-left, top-right, bottom-right, bottom-left (seen from the wrist)."""
    top = vmul(u, h + lift)
    bot = vmul(u, -(h + pad))
    return [vadd(vadd(c, vmul(side, -w)), top), vadd(vadd(c, vmul(side, w)), top),
            vadd(vadd(c, vmul(side, w)), bot), vadd(vadd(c, vmul(side, -w)), bot)]


def build_cage():
    cg = Cage()
    # Forearm: elbow (inside the sleeve) to the wrist, the muscle on the thumb side of the
    # back bulging in the upper half.
    bulge = lambda k: (lambda a: k * max(0.0, math.cos(a - math.radians(128))) ** 2)  # noqa: E731
    fore = [cg.ring(oval((0.0, 0.0, 0.075), 0.047, 0.043)),
            cg.ring(oval((0.0, 0.001, -0.06), 0.045, 0.036, bulge=bulge(0.10))),
            cg.ring(oval((0.0, 0.002, -0.165), 0.037, 0.027, bulge=bulge(0.05)))]
    # Wrist and palm (rounded boxes), knuckle line arched so the middle knuckle leads.
    kx = [-0.0385, -0.0180, 0.0010, 0.0195, 0.0365]
    kz = [-0.338, -0.347, -0.348, -0.342, -0.330]
    wrist = cg.ring(palm_ring([-0.032, -0.017, 0.0, 0.017, 0.031], [WRIST_Z] * 5, 0.0215, -0.017, arch=0.004, cup=0.0))
    mid = cg.ring(palm_ring([-0.043, -0.021, 0.0, 0.021, 0.042], [-0.296, -0.299, -0.300, -0.298, -0.293],
                            0.0185, -0.0175, arch=0.006, cup=0.004))
    knuck = cg.ring(palm_ring(kx, kz, 0.0170, -0.0150, arch=0.0045, cup=0.002))
    rings = fore + [wrist]
    for a, b in zip(rings, rings[1:]):
        cg.bridge(a, b, PART_FOREARM)
    cg.bridge(wrist, mid, PART_PALM, skip=(9,))       # 9: the thumb's socket
    cg.bridge(mid, knuck, PART_PALM)

    # Fingers from the four sockets along the knuckle ring.
    for k, f in enumerate(ORDER):
        base, d, lens, wb, wt = FINGERS[f]
        d = vnorm(d)
        side, u = frame(d)
        L = sum(lens)
        w = lambda s: (wb + (wt - wb) * s / L) * CAGE  # noqa: E731
        stops = [(0.008, 1.08, 0.86, 0.0018, 0.0),
                 (lens[0], 1.04, 0.84, 0.0010, 0.0),
                 (lens[0] + lens[1], 1.02, 0.82, 0.0006, 0.0),
                 (L - 0.0075, 1.0, 0.80, -0.0004, 0.0008),
                 (L - 0.0005, 0.62, 0.55, -0.0012, 0.0)]
        prev = [knuck[k], knuck[k + 1], knuck[8 - k], knuck[9 - k]]
        for s, kw, kh, lift, pad in stops:
            c = vadd(base, vmul(d, s))
            ring = cg.ring(quad_ring(c, side, u, w(s) * kw, w(s) * kh, lift, pad))
            cg.bridge(prev, ring, PART_FINGER[f])
            prev = ring
        cg.face(prev, PART_FINGER[f])

    # Thumb from the socket on the palm's side between the wrist and mid rings.
    sock = [wrist[0], mid[0], mid[9], wrist[9]]
    joints = [THUMB_MCP, THUMB_IP, THUMB_TIP]
    sizes = [(0.0125, 0.0115), (0.0112, 0.0098), (0.0096, 0.0085)]
    prev = sock
    pts = [THUMB_CMC] + joints
    for i, (c, (w, h)) in enumerate(zip(joints, sizes)):
        d = vnorm(vsub(pts[i + 1], pts[i]))
        side, u = _thumb_frame(d, THUMB_ROLL * (0.4, 0.8, 1.0)[i])
        if i == 2:
            c = vadd(c, vmul(d, -0.007))
        ring = cg.ring(_thumb_ring(c, side, u, w * CAGE, h * CAGE))
        cg.bridge(prev, ring, PART_THUMB)
        prev = ring
    d = vnorm(vsub(THUMB_TIP, THUMB_IP))
    side, u = _thumb_frame(d)
    ring = cg.ring(_thumb_ring(vadd(THUMB_TIP, vmul(d, -0.0005)), side, u, 0.0058, 0.005))
    cg.bridge(prev, ring, PART_THUMB)
    cg.face(ring, PART_THUMB)
    bmesh.ops.recalc_face_normals(cg.bm, faces=cg.bm.faces)
    return cg


def _thumb_frame(d, roll=THUMB_ROLL):
    """side: towards the wrist (along the socket's long edge); u: out of the nail."""
    prox = (0.0, 0.0, 1.0)
    side = vnorm(vsub(prox, vmul(d, prox[0] * d[0] + prox[1] * d[1] + prox[2] * d[2])))
    u = vnorm(vcross(d, side))
    if u[1] < 0:
        u = vmul(u, -1.0)
    c, s = math.cos(roll), math.sin(roll)
    return vadd(vmul(side, c), vmul(u, s)), vadd(vmul(u, c), vmul(side, -s))


def _thumb_ring(c, side, u, w, h):
    # socket order: wrist-top, mid-top, mid-bottom, wrist-bottom -> proximal/top first
    return [vadd(vadd(c, vmul(side, w)), vmul(u, h)), vadd(vadd(c, vmul(side, -w)), vmul(u, h)),
            vadd(vadd(c, vmul(side, -w)), vmul(u, -h)), vadd(vadd(c, vmul(side, w)), vmul(u, -h))]


def thumb_axes():
    """Per thumb segment: (direction, nail normal) in right-arm space."""
    pts = [THUMB_CMC, THUMB_MCP, THUMB_IP, THUMB_TIP]
    out = []
    for i in range(3):
        d = vnorm(vsub(pts[i + 1], pts[i]))
        out.append((d, _thumb_frame(d)[1]))
    return out


# =========================================================================== sleeve

def sleeve(bm, part_layer):
    """A shirt sleeve rolled up past the elbow: a lumpy roll, the sleeve going on to the
    shoulder behind it (off screen), tucked in at the front so you never see inside."""
    n = 14
    secs = [(-0.012, 0.0455, 0.0415), (-0.006, 0.054, 0.050), (0.008, 0.059, 0.055), (0.024, 0.0585, 0.0545),
            (0.036, 0.0535, 0.050), (0.042, 0.0555, 0.052), (0.06, 0.056, 0.0525), (0.16, 0.058, 0.055)]
    rings = []
    for k, (z, hw, hh) in enumerate(secs):
        ring = []
        for i in range(n):
            a = math.tau * i / n
            lump = 1.0 + (0.05 * math.sin(a * 3 + k * 1.3) + 0.03 * math.sin(a * 5 - k)) * (1 if 1 <= k <= 4 else 0.3)
            ring.append(bm.verts.new(B((math.cos(a) * hw * lump, 0.002 + math.sin(a) * hh * lump, z))))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new([a[i], a[j], b[j], b[i]])
            f[part_layer] = PART_SLEEVE
            f.smooth = True


# =========================================================================== mesh

def build_skin(name="arm_skin"):
    """The right arm's skin as a Blender object (subdivided cage + sleeve), with a face
    attribute "part" and no UVs yet."""
    cg = build_cage()
    me = bpy.data.meshes.new(name)
    cg.bm.to_mesh(me)
    cg.bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    mod = obj.modifiers.new("sub", "SUBSURF")
    mod.levels = mod.render_levels = 1
    mod.use_limit_surface = True
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    sub = bpy.data.meshes.new_from_object(ev, depsgraph=dg)
    obj.modifiers.clear()
    obj.data = sub
    bpy.data.meshes.remove(me)
    bm = bmesh.new()
    bm.from_mesh(sub)
    part = bm.faces.layers.int.get("part")
    sleeve(bm, part)
    bm.to_mesh(sub)
    bm.free()
    for poly in sub.polygons:
        poly.use_smooth = True
    return obj


def part_of_faces(me):
    a = me.attributes.get("part")
    return [d.value for d in a.data]


def vertex_weights(me, bones):
    """Per vertex {bone: weight}: each part the vertex touches weighs it along its own
    chain, and the vertex takes the average."""
    parts = part_of_faces(me)
    ch = chains(bones)
    touch = [set() for _ in me.vertices]
    for poly, pt in zip(me.polygons, parts):
        for v in poly.vertices:
            touch[v].add(pt)
    out = []
    for v, ps in zip(me.vertices, touch):
        p = G(v.co)
        acc = {}
        for pt in ps:
            chain, blend = ch[pt]
            for b, w in chain_weights(chain, blend, p).items():
                acc[b] = acc.get(b, 0.0) + w / len(ps)
        out.append(acc or {"forearm": 1.0})
    return out
