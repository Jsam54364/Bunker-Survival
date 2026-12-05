"""First-person arms: the right and left arm from the rolled-up sleeve to the fingertips,
skinned to a small skeleton so the game can pose them (grip, point, pinch, reach...), and the
wristwatch on the left wrist with a dosimeter badge on a second strap.

    python3 tools/blender/kit_body.py            # atlas + arms
    python3 tools/blender/kit_body.py arms

The skin is one connected surface (arms_mesh.py: a quad cage smoothed by subdivision) with
its own hand-painted texture (arms_paint.py), shared by both arms; the watch uses the body
atlas. Writes assets/kit/body/: body_skin.png (512 px, painted skin and sleeve),
kit_body_{clean,rusted,water}.png (8 x 8 cells of 128 px; only the clean one is used),
body_arms.glb (two armatures, rig_r and rig_l, each with its arm mesh) and body_kit.json
(atlas grid, bone list, palm, watch and badge placement, skin texel density).

Arm space (Godot axes): elbow at the origin, the arm points along -z with the palm down
(-y), so the back of the hand faces +y. The right hand's thumb is on -x; the left arm is
the mirror image (thumb on +x).
"""
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import arms_mesh as AM  # noqa: E402
import arms_paint as AP  # noqa: E402
import items_materials as IM  # noqa: E402
import kitlib  # noqa: E402
import pslib  # noqa: E402
from bunker_materials import grime  # noqa: E402
from derelict_materials import _hex, _rust  # noqa: E402
from kitlib import P, B, vadd, vsub, vmul, vnorm, vcross, vlen  # noqa: E402


# =========================================================================== materials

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


def gauze(r, px):
    """Bandage: off-white cotton weave in wrapped layers, grubby, a dried stain."""
    img, xx, yy = _canvas(px, "#d9d2bf")
    weave = (np.sin(xx * math.tau * 24) * np.sin(yy * math.tau * 24)) * 0.5 + 0.5
    img = img * (0.86 + 0.14 * weave)[..., None]
    layer = np.abs(((yy * 3 + xx * 0.5) % 1.0) - 0.5) < 0.03
    img[layer] = img[layer] * 0.72
    dirt = np.exp(-(((xx - 0.3) ** 2) / 0.02 + ((yy - 0.7) ** 2) / 0.01))
    img = img * (1 - 0.35 * dirt[..., None]) + _hex("#6a5a44") * 0.35 * dirt[..., None]
    stain = np.exp(-(((xx - 0.7) ** 2) / 0.006 + ((yy - 0.35) ** 2) / 0.01))
    img = img * (1 - 0.6 * stain[..., None]) + _hex("#5a1a10") * 0.6 * stain[..., None]
    return np.clip(img, 0, 1)


CELLS = {
    "strap":      (0, 0, (0.2, 0.2), "tile", False, strap),
    "steel":      (1, 0, (0.2, 0.2), "tile", True, IM.steel),
    "plastic":    (2, 0, (0.2, 0.2), "tile", False, IM.black_plastic),
    "watch_face": (3, 0, (1.0, 1.0), "fill", False, None),
    "badge":      (4, 0, (1.0, 1.0), "fill", False, None),
    "gauze":      (5, 0, (0.12, 0.12), "tile", False, None),
}
# Instrument faces get finer texels than the world (they have to be read): the game divides
# their density by this.
FINE = {"watch_face": 10.0, "badge": 5.0}
KIT = kitlib.Kit("body", CELLS, drawn={"watch_face": lambda r, px: watch_face(r, px), "badge": badge, "gauze": gauze},
                 grid=8)


# =========================================================================== watch

class Gear(P):
    """Watch, straps and badge: atlas-mapped kit geometry, all on the forearm bone."""

    def __init__(self, name):
        super().__init__(KIT, name, "arm")


def loft(p, sections, cell, sides=10, caps=(False, False)):
    """Rings along -z: sections [(centre, half_w, half_h)]. One UV island, u round, v along."""
    island = p.new_island()
    rings = []
    along = [0.0]
    for k, (c, hw, hh) in enumerate(sections):
        ring = []
        for i in range(sides):
            a = math.tau * i / sides
            pos = (c[0] + math.cos(a) * hw, c[1] + math.sin(a) * hh, c[2])
            nrm = vnorm((math.cos(a) / hw, math.sin(a) / hh, 0.0))
            ring.append((p.bm.verts.new(B(pos)), nrm))
        rings.append(ring)
        if k:
            along.append(along[-1] + vlen(vsub(c, sections[k - 1][0])))
    circ = math.tau * max(max(s[1], s[2]) for s in sections)
    for k in range(len(rings) - 1):
        for i in range(sides):
            j = (i + 1) % sides
            u0, u1 = circ * i / sides, circ * (i + 1) / sides
            mid = vnorm(vadd(rings[k][i][1], rings[k][j][1]))
            p._face([rings[k][i][0], rings[k][j][0], rings[k + 1][j][0], rings[k + 1][i][0]],
                    [(u0, along[k]), (u1, along[k]), (u1, along[k + 1]), (u0, along[k + 1])], cell, island, mid, True)
    for end, on in ((0, caps[0]), (-1, caps[1])):
        if on:
            cap = p.new_island()
            uvs = [(0.05 + 0.04 * math.cos(math.tau * i / sides), 0.05 + 0.04 * math.sin(math.tau * i / sides)) for i in range(sides)]
            p._face([v for v, _ in rings[end]], uvs, cell, cap, (0, 0, 1) if end == 0 else (0, 0, -1))
    return rings


def disc(p, c, r, sides, cell, uv_map):
    """A flat disc facing +y with planar UVs from uv_map(x, z) (metres)."""
    island = p.new_island()
    pts = [(c[0] + r * math.cos(math.tau * i / sides), c[1], c[2] + r * math.sin(math.tau * i / sides)) for i in range(sides)]
    vs = [p.bm.verts.new(B(q)) for q in pts]
    p._face(vs, [uv_map(q[0] - c[0], q[2] - c[2]) for q in pts], cell, island, (0, 1, 0))


def girth(me, z):
    """The skin's cross-section at z (arm space): centre y, half width, half height (where
    the plane z cuts the mesh's edges; the sleeve is further back)."""
    pts = [kitlib.G(v.co) for v in me.vertices]
    cut = []
    for e in me.edges:
        a, b = pts[e.vertices[0]], pts[e.vertices[1]]
        if (a[2] - z) * (b[2] - z) < 0:
            t = (z - a[2]) / (b[2] - a[2])
            cut.append(vadd(a, vmul(vsub(b, a), t)))
    xs = [abs(q[0]) for q in cut]
    ys = [q[1] for q in cut]
    top, bot = max(ys), min(ys)
    return (top + bot) / 2, max(xs), (top - bot) / 2


def build_watch(me):
    """Wristwatch (strap round the wrist, steel case, dial with 12 o'clock towards the
    little-finger side, crown at 3) and the dosimeter badge on its own strap further up.
    Built for the left arm (mirrored skin), so the little finger is on -x."""
    p = Gear("watch")
    z = AM.WATCH_Z
    cy, hw, hh = girth(me, z)
    sw, sh = hw + 0.0022, hh + 0.0022
    loft(p, [((0, cy, z + 0.009), sw, sh), ((0, cy, z - 0.009), sw - 0.0008, sh - 0.0008)], "strap", sides=14)
    fy = cy + sh + 0.0012
    p.lathe([(0, fy), (0.0185, fy), (0.0195, fy + 0.006), (0.0195, fy + 0.008), (0.0168, fy + 0.0095)], 14,
            ["steel", "steel", "steel", "steel"], c=(0.0, 0.0, z))
    disc(p, (0.0, fy + 0.0095, z), 0.0168, 16, "watch_face", lambda x, zz: (-zz, x))
    p.tube((0.0, fy + 0.005, z - 0.019), (0.0, fy + 0.005, z - 0.0235), 0.0024, 6, "steel", caps=True)
    bz = -0.192
    cy2, hw2, hh2 = girth(me, bz)
    bw, bh = hw2 + 0.002, hh2 + 0.002
    loft(p, [((0, cy2, bz + 0.006), bw, bh), ((0, cy2, bz - 0.006), bw - 0.0004, bh - 0.0004)], "strap", sides=14)
    by = cy2 + bh
    p.box((0.0, by + 0.003, bz), (0.024, 0.006, 0.017), "plastic", face_cells={"top": "badge"})
    extras = {"watch_centre": [0.0, round(fy + 0.0097, 5), z], "watch_radius": 0.0168,
              "badge_window": [0.0, round(by + 0.0062, 5), round(bz + 0.0014, 5)], "badge_window_radius": 0.0044}
    return p, extras


def build_bandage(me, name):
    """A bandage wrapped round the forearm below the elbow: a few uneven turns, a little
    proud of the skin, the loose end tucked. Shown only while you're bandaged."""
    p = Gear(name)
    z0, z1 = -0.248, -0.172
    turns = 4
    secs = []
    for k in range(turns * 2 + 1):
        z = z0 + (z1 - z0) * k / (turns * 2)
        cy, hw, hh = girth(me, z)
        lump = 0.0025 + 0.0012 * (k % 2)
        secs.append(((0.0, cy, z), hw + lump, hh + lump))
    loft(p, secs, "gauze", sides=12)
    return p


# =========================================================================== skin

def mirror(obj, name):
    """The left arm's skin: the right one mirrored across x (same UVs, same texture)."""
    me = obj.data.copy()
    me.name = name
    me.transform(Matrix.Scale(-1.0, 4, (1.0, 0.0, 0.0)))
    me.flip_normals()
    out = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(out)
    return out


def skin_material():
    m = bpy.data.materials.get("arm_skin") or bpy.data.materials.new("arm_skin")
    m.diffuse_color = (0.75, 0.55, 0.45, 1)
    return m


def weigh(obj, bones, weights, groups=None):
    groups = groups or {b: obj.vertex_groups.get(b) or obj.vertex_groups.new(name=b) for b in bones}
    for i, w in enumerate(weights):
        total = sum(w.values())
        for b, v in w.items():
            groups[b].add([i], v / total, "REPLACE")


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
    os.makedirs(KIT.out, exist_ok=True)

    right = AM.build_skin("arm_r")
    right.data.materials.append(skin_material())
    AP.unwrap(right)
    img, _ = AP.paint_skin(right)
    skin_path = os.path.join(KIT.out, "body_skin.png")
    Image.fromarray((img * 255 + 0.5).astype(np.uint8), "RGBA").save(skin_path)
    print("skin ->", skin_path)
    density = {g: round(AP.texel_density(right, group=g), 1) for g in ("hand", "forearm", "sleeve")}
    left = mirror(right, "arm_l")

    meta = {"cell_px": KIT.cell_px, "gutter_px": KIT.gutter, "fine": [], "arms": {},
            "skin": {"px": AP.SIZE, "density": density}}
    for name, k in FINE.items():
        cx, cy = CELLS[name][0], CELLS[name][1]
        meta["fine"].append({"rect": [cx * KIT.cell_px, cy * KIT.cell_px, (cx + 1) * KIT.cell_px, (cy + 1) * KIT.cell_px], "k": k})
    built = []
    for side, obj in (("r", right), ("l", left)):
        sx = 1.0 if side == "r" else -1.0
        bones = AM.bone_list(sx)
        weigh(obj, bones, AM.vertex_weights(obj.data, bones))
        extras = {}
        bobj = kitlib.to_object(KIT, build_bandage(obj.data, "bandage_" + side), mats)
        bobj.name = "bandage_" + side
        weigh(bobj, ["forearm"], [{"forearm": 1.0}] * len(bobj.data.vertices))
        if side == "l":
            gear, extras = build_watch(obj.data)
            gobj = kitlib.to_object(KIT, gear, mats)
            weigh(gobj, ["forearm"], [{"forearm": 1.0}] * len(gobj.data.vertices))
            for o in bpy.context.scene.objects:
                o.select_set(o in (obj, gobj))
            bpy.context.view_layer.objects.active = obj
            bpy.ops.object.join()
        built.append((side, obj, bones, extras, bobj))
    kitlib.bake_ao([b[1] for b in built] + [b[4] for b in built], distance=0.06)

    objs = []
    for side, obj, bones, extras, bobj in built:
        rig = make_rig("rig_" + side, bones)
        for o in (obj, bobj):
            o.parent = rig
            mod = o.modifiers.new("Armature", "ARMATURE")
            mod.object = rig
        objs += [rig, obj, bobj]
        tris = sum(len(poly.vertices) - 2 for poly in obj.data.polygons)
        sx = 1.0 if side == "r" else -1.0
        print(f"  arm_{side}: {tris} tris, {len(bones)} bones")
        meta["arms"][side] = {"tris": tris, "bones": list(bones.keys()), "palm": [-0.004 * sx, 0.0, -0.302], **extras}
    for o in bpy.context.scene.objects:
        o.select_set(o in objs)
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
