"""Paints the arm's skin texture: the mesh is unwrapped once, every texel is traced back to
the point of the arm it covers (rest pose, right-arm space), and its colour is worked out
there - so a crease or a nail lands where it is on the hand however the UV islands fell.

Bare, weathered skin in the hand-painted PS1/PS2 style: warm base with mottling, redder
knuckles, pinker palms and fingertips, nails with dirt under them, knuckle wrinkles, palm
and finger creases, tendons and veins on the back of the hand, a few old scratches, grime
worked into every crease. The rolled sleeve is olive drab cotton with dark folds.
"""
import math

import bmesh
import bpy
import numpy as np

import arms_mesh as AM
from kitlib import G, vnorm, vsub

SIZE = 512


# =========================================================================== unwrap

# Texture space by how close you see it: the hand gets the most, the forearm and the
# sleeve (always further off) less. The game shows every part at one texel size anyway.
GROUPS = ((("hand",), 1.0), (("forearm",), 0.55), (("sleeve",), 0.45))


def _group(part):
    if part == AM.PART_FOREARM:
        return "forearm"
    if part == AM.PART_SLEEVE:
        return "sleeve"
    return "hand"


def unwrap(obj, margin=0.01):
    bpy.context.view_layer.objects.active = obj
    for o in bpy.context.scene.objects:
        o.select_set(o is obj)
    me = obj.data
    if not me.uv_layers:
        me.uv_layers.new(name="UVMap")
    parts = AM.part_of_faces(me)
    bpy.context.tool_settings.mesh_select_mode = (False, False, True)
    bpy.ops.object.mode_set(mode="EDIT")
    for names, scale in GROUPS:
        bm = bmesh.from_edit_mesh(me)
        for f in bm.faces:
            f.select_set(False)
        for f in bm.faces:
            if _group(parts[f.index]) in names:
                f.select_set(True)
        bmesh.update_edit_mesh(me)
        bpy.ops.uv.smart_project(angle_limit=math.radians(58), island_margin=margin, area_weight=0.0,
                                 correct_aspect=True, scale_to_bounds=False)
        # Each smart project fills the square on its own: bring the group to a common
        # density first, then apply its share.
        bpy.ops.object.mode_set(mode="OBJECT")
        k = scale / texel_density(obj, 1.0, names[0])
        uv = me.uv_layers.active.data
        for poly, pt in zip(me.polygons, parts):
            if _group(pt) in names:
                for li in poly.loop_indices:
                    uv[li].uv = uv[li].uv * k
        bpy.ops.object.mode_set(mode="EDIT")
    bm = bmesh.from_edit_mesh(me)
    for f in bm.faces:
        f.select_set(True)
    bmesh.update_edit_mesh(me)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, rotate_method="ANY", scale=True, margin=margin, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")


def texel_density(obj, size=SIZE, group=None):
    """Average texture pixels per metre over the skin (or one group of parts)."""
    me = obj.data
    parts = AM.part_of_faces(me)
    uv = me.uv_layers.active.data
    me.calc_loop_triangles()
    area3 = area2 = 0.0
    for t in me.loop_triangles:
        if group and _group(parts[t.polygon_index]) != group:
            continue
        a, b, c = (me.vertices[v].co for v in t.vertices)
        area3 += (b - a).cross(c - a).length * 0.5
        ua, ub, uc = (uv[l].uv for l in t.loops)
        area2 += abs((ub.x - ua.x) * (uc.y - ua.y) - (uc.x - ua.x) * (ub.y - ua.y)) * 0.5
    return math.sqrt(area2 / area3) * size


# =========================================================================== raster

def rasterise(obj, size=SIZE):
    """Per texel: position, normal (right-arm space), part id; plus the coverage mask."""
    me = obj.data
    me.calc_loop_triangles()
    uv = me.uv_layers.active.data
    parts = AM.part_of_faces(me)
    pos = np.array([G(v.co) for v in me.vertices], np.float64)
    nrm = np.array([G(v.normal) for v in me.vertices], np.float64)
    P = np.zeros((size, size, 3))
    N = np.zeros((size, size, 3))
    part = np.full((size, size), -1, np.int32)
    for t in me.loop_triangles:
        q = np.array([[uv[l].uv.x * size - 0.5, (1.0 - uv[l].uv.y) * size - 0.5] for l in t.loops])
        x0, y0 = np.floor(q.min(0)).astype(int)
        x1, y1 = np.ceil(q.max(0)).astype(int)
        x0, y0 = max(x0, 0), max(y0, 0)
        x1, y1 = min(x1, size - 1), min(y1, size - 1)
        if x1 < x0 or y1 < y0:
            continue
        yy, xx = np.mgrid[y0:y1 + 1, x0:x1 + 1]
        (ax, ay), (bx, by), (cx, cy) = q
        det = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(det) < 1e-12:
            continue
        l0 = ((by - cy) * (xx - cx) + (cx - bx) * (yy - cy)) / det
        l1 = ((cy - ay) * (xx - cx) + (ax - cx) * (yy - cy)) / det
        l2 = 1.0 - l0 - l1
        eps = -0.02
        inside = (l0 >= eps) & (l1 >= eps) & (l2 >= eps)
        if not inside.any():
            continue
        vi = list(t.vertices)
        L = np.stack([l0, l1, l2], -1)[inside]
        P[yy[inside], xx[inside]] = L @ pos[vi]
        n = L @ nrm[vi]
        N[yy[inside], xx[inside]] = n / np.linalg.norm(n, axis=1, keepdims=True)
        part[yy[inside], xx[inside]] = parts[t.polygon_index]
    return P, N, part


def dilate(img, mask, steps=10):
    """Grow the painted islands outwards so mip levels and texel snapping never pick up the
    empty space between them."""
    img = img.copy()
    m = mask.copy()
    for _ in range(steps):
        acc = np.zeros_like(img)
        cnt = np.zeros(m.shape)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
            sm = np.roll(np.roll(m, dy, 0), dx, 1)
            si = np.roll(np.roll(img, dy, 0), dx, 1)
            acc += si * sm[..., None]
            cnt += sm
        grow = (~m) & (cnt > 0)
        img[grow] = acc[grow] / cnt[grow][:, None]
        m = m | grow
    img[~m] = img[m].mean(0)
    return img


# =========================================================================== noise

def _hash(ix, iy, iz, seed):
    h = (ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791) ^ (seed * 2654435761)
    h = (h ^ (h >> 13)) * 1274126177
    return ((h ^ (h >> 16)) & 0xFFFF) / 65535.0


def vnoise(P, freq, seed=0):
    """Smooth 3D value noise in [0, 1], freq = cycles per metre."""
    p = P * freq + seed * 17.13
    i = np.floor(p).astype(np.int64)
    f = p - i
    f = f * f * (3 - 2 * f)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (f[..., 0] if dx else 1 - f[..., 0]) * (f[..., 1] if dy else 1 - f[..., 1]) * (f[..., 2] if dz else 1 - f[..., 2])
                out = out + w * _hash(i[..., 0] + dx, i[..., 1] + dy, i[..., 2] + dz, seed)
    return out


def fbm(P, freq, octaves=3, seed=0):
    tot, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        tot = tot + amp * vnoise(P, freq * 2 ** o, seed + o)
        norm += amp
        amp *= 0.5
    return tot / norm


def hexc(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def mix(col, target, a):
    a = np.clip(a, 0.0, 1.0)[..., None]
    return col * (1 - a) + hexc(target) * a if isinstance(target, str) else col * (1 - a) + target * a


def seg_dist(pts2, a, b):
    """Distance from 2D points to segment a-b."""
    a, b = np.array(a), np.array(b)
    d = b - a
    t = np.clip(((pts2 - a) @ d) / max(d @ d, 1e-12), 0, 1)
    return np.linalg.norm(pts2 - (a + t[:, None] * d), axis=1)


def poly_dist(pts2, poly):
    return np.min([seg_dist(pts2, poly[i], poly[i + 1]) for i in range(len(poly) - 1)], axis=0)


# =========================================================================== painting

def finger_coords(Pf, f):
    """s: metres from the knuckle along the finger; phi: angle round it, 0 = back of the
    finger (nail side), +-pi = the palm side."""
    j = np.array(AM.finger_joints(f))
    d = np.array(vnorm(AM.FINGERS[f][1]))
    side, u = AM.frame(tuple(d))
    r = Pf - j[0]
    s = r @ d
    rr = r - s[:, None] * d
    phi = np.arctan2(rr @ np.array(side), rr @ np.array(u))
    return s, phi


def thumb_coords(Pt):
    pts = np.array([AM.THUMB_CMC, AM.THUMB_MCP, AM.THUMB_IP, AM.THUMB_TIP])
    axes = AM.thumb_axes()
    best = np.full(len(Pt), 1e9)
    s = np.zeros(len(Pt))
    phi = np.zeros(len(Pt))
    run = 0.0
    for i in range(3):
        a, b = pts[i], pts[i + 1]
        L = np.linalg.norm(b - a)
        d = (b - a) / L
        t = np.clip((Pt - a) @ d / L, 0, 1)
        q = a + t[:, None] * L * d
        dist = np.linalg.norm(Pt - q, axis=1)
        take = dist < best
        best[take] = dist[take]
        s[take] = run + t[take] * L
        u = np.array(axes[i][1])
        side = np.cross(d, u)
        rr = Pt - q
        phi[take] = np.arctan2(rr[take] @ side, rr[take] @ u)
        run += L
    return s, phi, run


def wrinkles(s, phi, at, n=3, gap=0.0016, width=0.00055, spread=1.1, curve=0.0012):
    """Short curved lines across a joint on the back of a finger."""
    out = np.zeros_like(s)
    ok = np.abs(phi) < spread
    for k in range(n):
        o = (k - (n - 1) / 2) * gap
        line = at + o + curve * (phi / spread) ** 2
        fade = 1.0 - np.abs(phi) / spread
        out = np.maximum(out, (np.abs(s - line) < width) * fade * ok * (1.0 - 0.25 * abs(k - (n - 1) / 2)))
    return out


def paint(P, N, part, mask):
    sz = P.shape[0]
    flat = mask.reshape(-1)
    Pm = P.reshape(-1, 3)[flat]
    Nm = N.reshape(-1, 3)[flat]
    pt = part.reshape(-1)[flat]
    n_ = len(Pm)
    col = np.zeros((n_, 3))

    # --- base skin: warm tan, mottled, with a tanned back and paler underside
    m1 = fbm(Pm, 38.0, 3, 1)
    m2 = vnoise(Pm, 160.0, 7)
    col[:] = hexc("#b5805f")
    col = mix(col, "#c99474", smooth(0.45, 0.75, m1) * 0.8)
    col = mix(col, "#9e6a50", smooth(0.55, 0.85, m2) * 0.35)
    up = Nm[:, 1]
    col = mix(col, "#cf9d82", smooth(-0.2, -0.8, up) * 0.55)       # palms, underside: paler, pinker
    col = mix(col, "#a26a4e", smooth(0.3, 0.9, up) * 0.25)         # sun on the backs

    skin = pt != AM.PART_SLEEVE
    dirt = np.zeros(n_)          # grime amount, applied at the end
    dark = np.zeros(n_)          # line work (creases), applied at the end

    # --- forearm: muscle shading, hair, veins on the inside
    fa = pt == AM.PART_FOREARM
    if fa.any():
        Pf = Pm[fa]
        ang = np.arctan2(Pf[:, 0], Pf[:, 1] - 0.002)      # 0 on top, + towards the little finger
        z = Pf[:, 2]
        groove = np.exp(-((ang + 0.25) / 0.35) ** 2) * smooth(-0.22, -0.08, z) * smooth(0.05, -0.04, z)
        c = col[fa]
        c = mix(c, "#9a6449", groove * 0.45)
        ridge = np.exp(-((ang + 1.05) / 0.4) ** 2) * smooth(-0.2, -0.06, z)
        c = mix(c, "#cf9a7a", ridge * 0.35)
        hair_zone = smooth(1.4, 0.4, np.abs(ang)) * smooth(-0.24, -0.15, z)
        h = vnoise(Pf * np.array([1.0, 1.0, 0.28]), 900.0, 11)
        c = mix(c, "#5b3b2b", (h > 0.82) * hair_zone * 0.55)
        inner = smooth(2.0, 2.8, np.abs(ang))
        vz = np.sin(z * 55.0 + 1.3) * 0.18 + 2.75
        vein = np.exp(-((np.abs(ang) - vz) / 0.07) ** 2) * inner * smooth(-0.24, -0.12, z)
        c = mix(c, "#8f8a8c", vein * 0.35)
        col[fa] = c

    # --- palm and back of the hand
    pa = pt == AM.PART_PALM
    if pa.any():
        Pp, Np = Pm[pa], Nm[pa]
        x, z = Pp[:, 0], Pp[:, 2]
        xz = np.stack([x, z], 1)
        back = smooth(0.1, 0.5, Np[:, 1])
        front = smooth(-0.1, -0.5, Np[:, 1])
        c = col[pa]
        lines = np.zeros(len(Pp))
        # tendons from each knuckle to the wrist (lighter ridges), dips between them
        for f in AM.ORDER:
            k = np.array(AM.FINGERS[f][0])
            w = np.array([0.0, AM.WRIST_Z + 0.008])
            dd = seg_dist(xz, (k[0], k[2] + 0.004), (w[0] + k[0] * 0.25, w[1]))
            c = mix(c, "#d29e7e", np.exp(-(dd / 0.0022) ** 2) * back * 0.35)
            # knuckle: redder, with a wrinkle or two
            kd = np.hypot(x - k[0], (z - k[2] - 0.002) * 1.3)
            c = mix(c, "#a95f4b", np.exp(-(kd / 0.0062) ** 2) * back * 0.55)
            c = mix(c, "#e0ad8f", np.exp(-(kd / 0.0025) ** 2) * back * 0.4)
        for a, b in zip(AM.ORDER, AM.ORDER[1:]):
            ka, kb = np.array(AM.FINGERS[a][0]), np.array(AM.FINGERS[b][0])
            m = (ka + kb) / 2
            dd = np.hypot(x - m[0], (z - m[2]) * 0.5)
            dirt = _put(dirt, pa, np.exp(-(dd / 0.006) ** 2) * back * 0.5)
        # veins on the back: two forks from the wrist
        for poly in ([(-0.004, -0.262), (-0.008, -0.29), (-0.017, -0.318), (-0.019, -0.332)],
                     [(-0.008, -0.29), (0.004, -0.312), (0.009, -0.33)],
                     [(0.012, -0.26), (0.018, -0.29), (0.02, -0.322)]):
            vd = poly_dist(xz, poly)
            c = mix(c, "#9a6e66", np.exp(-(vd / 0.0017) ** 2) * back * 0.3)
        # an old scratch across the back
        sd = seg_dist(xz, (0.006, -0.278), (0.026, -0.300))
        c = mix(c, "#8e4c3e", (sd < 0.0007) * back * 0.75)
        c = mix(c, "#d7a68c", ((sd > 0.0007) & (sd < 0.0016)) * back * 0.35)
        # palm: creases (heart, head and life lines) and the wrist bracelets
        for poly, wdt in (([(0.040, -0.322), (0.022, -0.331), (0.004, -0.337), (-0.012, -0.341), (-0.018, -0.336)], 0.0007),
                          ([(-0.041, -0.318), (-0.022, -0.318), (0.0, -0.315), (0.026, -0.309)], 0.0006),
                          ([(-0.041, -0.317), (-0.031, -0.300), (-0.022, -0.283), (-0.016, -0.268), (-0.013, -0.258)], 0.0007),
                          ([(-0.028, -0.2565), (0.0, -0.2575), (0.028, -0.2565)], 0.0005),
                          ([(-0.025, -0.2505), (0.0, -0.2515), (0.025, -0.2505)], 0.0004)):
            lines = np.maximum(lines, (poly_dist(xz, poly) < wdt) * front)
        c = mix(c, "#dba48e", front * smooth(0.0, 0.012, np.abs(x + 0.03)) * np.exp(-((z + 0.29) / 0.02) ** 2) * 0.3)
        col[pa] = c
        dark[np.where(pa)[0]] = np.maximum(dark[pa], lines * 0.45)

    # --- fingers
    for f in AM.ORDER:
        sel = pt == AM.PART_FINGER[f]
        if not sel.any():
            continue
        s, phi = finger_coords(Pm[sel], f)
        lens = AM.FINGERS[f][2]
        L = sum(lens)
        j1, j2 = lens[0], lens[0] + lens[1]
        c = col[sel]
        back = smooth(1.5, 0.9, np.abs(phi))
        palm = smooth(2.0, 2.6, np.abs(phi))
        # knuckle redness, wrinkles over the joints
        for jt, rad in ((j1, 0.0045), (j2, 0.0035)):
            c = mix(c, "#a9614c", np.exp(-((s - jt) / rad) ** 2) * back * 0.5)
        wr = np.maximum(wrinkles(s, phi, j1, 3, 0.0017), wrinkles(s, phi, j2, 2, 0.0015))
        # palm side: pads pinker, creases at each joint
        c = mix(c, "#d9a18c", palm * 0.35)
        cr = np.zeros(len(s))
        for at in (0.010, j1 - 0.001, j1 + 0.0012, j2):
            cr = np.maximum(cr, (np.abs(s - at) < 0.0005) * palm)
        # fingertip: pinker, sooty on the pad
        tipz = smooth(L - 0.012, L - 0.002, s)
        c = mix(c, "#c98a78", tipz * 0.45)
        dirt = _put(dirt, sel, tipz * palm * 0.45)
        # nail
        c, nail_dirt, nail_line = nail(c, s, phi, L - lens[2] * 0.62, L - 0.0006, 0.92)
        dirt = _put(dirt, sel, nail_dirt)
        # grime in the gaps between the fingers near the base
        side_gap = smooth(1.2, 1.6, np.abs(phi)) * smooth(0.02, 0.004, s)
        dirt = _put(dirt, sel, side_gap * 0.45)
        col[sel] = c
        dark = _put(dark, sel, np.maximum(wr * 0.55, np.maximum(cr * 0.6, nail_line)))

    # --- thumb
    th = pt == AM.PART_THUMB
    if th.any():
        s, phi, L = thumb_coords(Pm[th])
        c = col[th]
        back = smooth(1.5, 0.9, np.abs(phi))
        palm = smooth(2.0, 2.6, np.abs(phi))
        seg1 = np.linalg.norm(np.subtract(AM.THUMB_MCP, AM.THUMB_CMC))
        seg2 = seg1 + np.linalg.norm(np.subtract(AM.THUMB_IP, AM.THUMB_MCP))
        c = mix(c, "#a9614c", np.exp(-((s - seg1) / 0.005) ** 2) * back * 0.45)
        c = mix(c, "#a9614c", np.exp(-((s - seg2) / 0.004) ** 2) * back * 0.4)
        wr = np.maximum(wrinkles(s, phi, seg2, 3, 0.0018), wrinkles(s, phi, seg1, 2, 0.0022))
        c = mix(c, "#d9a18c", palm * 0.35)
        cr = (np.abs(s - seg2) < 0.0005) * palm
        tipz = smooth(L - 0.012, L - 0.002, s)
        c = mix(c, "#c98a78", tipz * 0.4)
        c, nail_dirt, nail_line = nail(c, s, phi, seg2 + 0.009, L - 0.0006, 1.0)
        col[th] = c
        dirt = _put(dirt, th, nail_dirt + tipz * palm * 0.4)
        dark = _put(dark, th, np.maximum(wr * 0.55, np.maximum(cr * 0.6, nail_line)))

    # --- painted form shading on the skin: sides of the fingers a touch darker
    for f in AM.ORDER:
        sel = pt == AM.PART_FINGER[f]
        _, phi = finger_coords(Pm[sel], f)
        col[sel] = mix(col[sel], "#8a5640", np.exp(-((np.abs(phi) - 1.57) / 0.45) ** 2) * 0.22)

    # --- grime: smudges, then everything collected above, then line work
    smudge = smooth(0.58, 0.8, fbm(Pm, 60.0, 3, 23)) * 0.5 + smooth(0.75, 0.92, vnoise(Pm, 300.0, 29)) * 0.15
    grime = np.clip(dirt + smudge * (up > -0.3) * 0.6, 0, 1) * skin
    col = mix(col, "#4e3a2c", grime * 0.75)
    col = mix(col, "#5a3526", dark * skin)

    # --- sleeve: olive drab, dark in the folds, a stitched hem
    sl = pt == AM.PART_SLEEVE
    if sl.any():
        Ps, Ns = Pm[sl], Nm[sl]
        r = np.hypot(Ps[:, 0], Ps[:, 1] - 0.002)
        ang = np.arctan2(Ps[:, 0], Ps[:, 1])
        weave = vnoise(Ps, 700.0, 41)
        c = np.tile(hexc("#5b5a3b"), (len(Ps), 1))
        c = mix(c, "#6a6946", smooth(0.4, 0.8, fbm(Ps, 45.0, 3, 43)) * 0.7)
        c = mix(c, "#4b4a30", (weave > 0.6) * 0.3)
        radial = (Ns[:, 0] * Ps[:, 0] + Ns[:, 1] * (Ps[:, 1] - 0.002)) / np.maximum(r, 1e-6)
        c = mix(c, "#2e2d1d", smooth(0.85, 0.35, radial) * 0.6)           # folds facing in
        z = Ps[:, 2]
        hem = (np.abs(z - 0.031) < 0.0012) | (np.abs(z + 0.008) < 0.0009)
        c = mix(c, "#3a3925", hem * 0.6)
        stitch = (np.abs(z - 0.0275) < 0.0006) & (np.sin(ang * 70) > 0.2)
        c = mix(c, "#8a8463", stitch * 0.7)
        c = mix(c, "#3c3324", smooth(0.65, 0.85, fbm(Ps, 25.0, 2, 47)) * 0.5)
        col[sl] = c

    out = np.zeros((sz * sz, 3))
    out[flat] = col
    return out.reshape(sz, sz, 3)


def _put(arr, sel, vals):
    out = arr.copy()
    out[sel] = np.maximum(out[sel], vals)
    return out


def nail(c, s, phi, start, end, half_ang):
    """A fingernail on the back of the last segment: pink plate, pale lunula, cream free
    edge with a dark rim of dirt under it, darker side grooves and cuticle."""
    L = end - start
    t = (s - start) / L
    a = np.abs(phi) / half_ang
    shape = (t > 0) & (t < 1) & (a < 1.0 - 0.35 * np.clip(1 - t * 4, 0, 1) ** 2)
    c = mix(c, "#d7a99a", shape * 0.9)
    c = mix(c, "#e3c4b6", shape * (t < 0.22) * (a < 0.55) * 0.6)
    free = shape * (t > 0.84)
    c = mix(c, "#e6d8c2", free * 0.9)
    edge = (np.abs(t - 0.84) < 0.06) & (a < 0.95)
    rim = ((a > 0.82) & (a < 1.12) & (t > 0.02) & (t < 0.9)) | ((np.abs(t) < 0.07) & (a < 1.0))
    dirt = edge * 0.9
    line = rim * 0.45
    return c, dirt, line


# =========================================================================== blood

# Where you get hurt (right-arm space): the back of the forearm and hand, the outer edge
# of the hand, a knuckle. Blood spreads from these as you get worse.
WOUNDS = [((0.012, 0.03, -0.17), 1.0), ((-0.03, 0.02, -0.09), 0.85), ((0.02, 0.012, -0.295), 0.9),
          ((0.04, -0.005, -0.31), 0.7), ((-0.012, 0.012, -0.345), 0.6)]


def blood_map(P, N, part, mask):
    """Per texel: how bad things must get before it's bloody (0 = first, 1 = never).
    Spreads from the wound spots, runs downhill along the arm, splashes onto the fingers."""
    sz = P.shape[0]
    flat = mask.reshape(-1)
    Pm = P.reshape(-1, 3)[flat]
    pt = part.reshape(-1)[flat]
    t = np.ones(len(Pm))
    for c, k in WOUNDS:
        d = Pm - np.array(c)
        d[:, 2] *= 0.55     # runs along the arm
        dist = np.linalg.norm(d, axis=1)
        t = np.minimum(t, dist / 0.07 / k)
    splat = fbm(Pm, 90.0, 3, 71)
    drops = smooth(0.72, 0.8, vnoise(Pm, 260.0, 73))
    t = t * 0.75 + (1.0 - splat) * 0.35 - drops * 0.25
    t = np.where(pt == AM.PART_SLEEVE, 1.0, t)
    out = np.ones(sz * sz)
    out[flat] = np.clip(t, 0.02, 1.0)
    return out.reshape(sz, sz)


# =========================================================================== entry

def paint_skin(obj, size=SIZE):
    """RGBA: the painted skin, and in alpha the blood threshold (blood_map)."""
    P, N, part = rasterise(obj, size)
    mask = part >= 0
    img = paint(P, N, part, mask)
    bl = blood_map(P, N, part, mask)
    rgba = np.concatenate([img, bl[..., None]], axis=2)
    rgba = dilate(rgba, mask, 12)
    return np.clip(rgba, 0, 1), mask
