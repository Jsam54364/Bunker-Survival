"""Bunker kit: the texture atlas (clean + rusted) and every modular piece, built from code.

    python3 tools/blender/kit_bunker.py            # atlas + pieces
    python3 tools/blender/kit_bunker.py atlas      # just the atlas
    python3 tools/blender/kit_bunker.py pieces     # just the pieces

Output (assets/kit/bunker/):
    kit_bunker_clean.png, kit_bunker_rusted.png   1024 px atlas, 4 x 4 cells of 256 px
    bunker_kit.glb                                every piece as its own object, at the origin
    bunker_kit.json                               per piece: kind, bounds, collision boxes,
                                                  anchors (bulb, lever, ...), triangle count

Pieces are modelled in Godot coordinates (x right, y up, +z toward the viewer / into the
room) and converted for Blender. Grid: 2 m cells, 3 m storeys. Wall-type pieces stand on a
cell edge at z = 0 with their face at z = +0.15 (half the 0.3 m wall), facing +z.

Each face belongs to a UV island tagged with an atlas cell. Islands keep real-world UVs
in metres; tiling cells fit them at the cell's own scale (structural pieces line up across
the grid), 'fill' cells stretch them over the whole cell. Both atlases share one layout,
so condition variants are just a different texture on the same mesh.

Per-piece ambient occlusion is baked with Cycles and stored in the second UV map (u = AO),
which avoids any colour-space conversion on the way into Godot.
"""
import json
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pslib  # noqa: E402
import bunker_materials as M  # noqa: E402
import bpy  # noqa: E402
import bmesh  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector  # noqa: E402

OUT = os.path.join(pslib.ROOT, "assets", "kit", "bunker")
ATLAS_PX = 1024
CELL_PX = 256
GUTTER = 8
USE_PX = CELL_PX - 2 * GUTTER

# name: (column, row, world size (w, h) in metres, mode, metal, material fn)
CELLS = {
    "floor":     (0, 0, (2.0, 2.0), "tile", False, M.floor),
    "wall":      (1, 0, (2.0, 3.0), "tile", False, M.wall),
    "ceiling":   (2, 0, (2.0, 2.0), "tile", False, M.ceiling),
    "concrete":  (3, 0, (2.0, 2.0), "tile", False, M.concrete),
    "olive":     (0, 1, (1.5, 1.5), "tile", True, M.olive),
    "steel":     (1, 1, (1.0, 1.0), "tile", True, M.steel),
    "yellow":    (2, 1, (0.6, 0.6), "tile", True, M.yellow),
    "red":       (3, 1, (0.6, 0.6), "tile", True, M.red),
    "machine":   (0, 2, (1.5, 1.5), "tile", True, M.machine),
    "hazard":    (1, 2, (1.0, 1.0), "tile", True, M.hazard),
    "blastdoor": (2, 2, (1.7, 2.35), "fill", True, M.blastdoor),
    "rubber":    (3, 2, (0.5, 0.5), "tile", False, M.rubber),
    "crate":     (0, 3, (1.0, 1.0), "fill", False, M.crate),
    "fabric":    (1, 3, (1.0, 1.0), "tile", False, M.fabric),
    "wood":      (2, 3, (1.0, 1.0), "tile", False, M.wood),
    "decals":    (3, 3, (1.0, 1.0), "fill", True, None),
}
CELL_NAMES = list(CELLS)
VARIANTS = {"clean": 0.0, "rusted": 1.0}

T = 0.15   # half wall thickness
H = 3.0    # storey height


# =========================================================================== atlas

def build_atlas():
    os.makedirs(OUT, exist_ok=True)
    for variant, r in VARIANTS.items():
        atlas = np.zeros((ATLAS_PX, ATLAS_PX, 3), np.uint8)
        for name, (cx, cy, size, mode, metal, fn) in CELLS.items():
            if fn is None:
                rgb = M.decals(r, USE_PX)
            else:
                rgb = pslib.bake_array(lambda nb, fn=fn, size=size: fn(nb, r, size), size=USE_PX)
            img8 = pslib.reduce(rgb, colors=256, dither=2.0)
            tiles = mode == "tile"
            img8 = pslib.pad(img8, GUTTER, wrap_x=tiles, wrap_y=tiles and name != "wall")
            atlas[cy * CELL_PX:(cy + 1) * CELL_PX, cx * CELL_PX:(cx + 1) * CELL_PX] = img8
            print(f"  {variant:6s} {name}")
        print("atlas ->", pslib.save_rgb(os.path.join(OUT, f"kit_bunker_{variant}.png"), atlas))


# =========================================================================== modelling

def B(p):
    """Godot (x, y, z) -> Blender vector."""
    return Vector((p[0], -p[2], p[1]))


def G(v):
    """Blender vector -> Godot (x, y, z)."""
    return (v.x, v.z, -v.y)


def vadd(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def vsub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def vmul(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


def vlen(a):
    return math.sqrt(a[0] ** 2 + a[1] ** 2 + a[2] ** 2)


def vnorm(a):
    l = vlen(a)
    return (a[0] / l, a[1] / l, a[2] / l)


def vcross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def roty(p, yaw):
    c, s = math.cos(yaw), math.sin(yaw)
    return (p[0] * c + p[2] * s, p[1], -p[0] * s + p[2] * c)


class P:
    """One kit piece being modelled."""

    def __init__(self, name, kind="prop"):
        self.name = name
        self.kind = kind
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.cell_l = self.bm.faces.layers.int.get("cell") or self.bm.faces.layers.int.new("cell")
        self.isl_l = self.bm.faces.layers.int.get("island") or self.bm.faces.layers.int.new("island")
        self.islands = 0
        self.collide = []
        self.anchors = {}
        self.extra = {}

    def new_island(self):
        self.islands += 1
        return self.islands

    def _face(self, verts, uvs, cell, island, normal, smooth=False):
        f = self.bm.faces.new(verts)
        for loop, uv in zip(f.loops, uvs):
            loop[self.uv].uv = uv
        f[self.cell_l] = cell if isinstance(cell, int) else CELL_KEYS[cell]
        f[self.isl_l] = island
        f.smooth = smooth
        f.normal_update()
        if normal is not None and f.normal.dot(B(normal)) < 0:
            f.normal_flip()
        return f

    # -- primitives (Godot coordinates)
    def quad(self, p0, p1, p2, p3, cell, normal, island=None, uv0=(0.0, 0.0)):
        """p0 top-left, p1 top-right, p2 bottom-right, p3 bottom-left, seen from the front.
        UVs in metres: u along p0->p1, v along p0->p3."""
        island = island or self.new_island()
        w = vlen(vsub(p1, p0))
        h = vlen(vsub(p3, p0))
        vs = [self.bm.verts.new(B(p)) for p in (p0, p1, p2, p3)]
        u, v = uv0
        return self._face(vs, [(u, v), (u + w, v), (u + w, v + h), (u, v + h)], cell, island, normal)

    def grid(self, o, ue, ve, nu, nv, cell, normal, island=None, uv0=(0.0, 0.0)):
        """Subdivided quad from corner o along edges ue (right) and ve (down)."""
        island = island or self.new_island()
        lu, lv = vlen(ue), vlen(ve)
        rows = []
        for j in range(nv + 1):
            row = []
            for i in range(nu + 1):
                row.append(self.bm.verts.new(B(vadd(o, vadd(vmul(ue, i / nu), vmul(ve, j / nv))))))
            rows.append(row)
        for j in range(nv):
            for i in range(nu):
                vs = [rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]]
                uvs = [(uv0[0] + lu * a / nu, uv0[1] + lv * b / nv)
                       for a, b in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))]
                self._face(vs, uvs, cell, island, normal)
        return island

    def box(self, c, s, cell, yaw=0.0, skip=(), face_cells=None, island=None):
        """Box at centre c, size s. Faces: top bottom front(+z) back(-z) left(-x) right(+x).
        Every face is its own UV island unless `island` is given."""
        hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
        faces = {
            "front": ((-hx, hy, hz), (hx, hy, hz), (hx, -hy, hz), (-hx, -hy, hz), (0, 0, 1)),
            "back": ((hx, hy, -hz), (-hx, hy, -hz), (-hx, -hy, -hz), (hx, -hy, -hz), (0, 0, -1)),
            "right": ((hx, hy, hz), (hx, hy, -hz), (hx, -hy, -hz), (hx, -hy, hz), (1, 0, 0)),
            "left": ((-hx, hy, -hz), (-hx, hy, hz), (-hx, -hy, hz), (-hx, -hy, -hz), (-1, 0, 0)),
            "top": ((-hx, hy, -hz), (hx, hy, -hz), (hx, hy, hz), (-hx, hy, hz), (0, 1, 0)),
            "bottom": ((-hx, -hy, hz), (hx, -hy, hz), (hx, -hy, -hz), (-hx, -hy, -hz), (0, -1, 0)),
        }
        for key, (a, b, cc, d, n) in faces.items():
            if key in skip:
                continue
            pts = [vadd(c, roty(p, yaw)) for p in (a, b, cc, d)]
            fc = (face_cells or {}).get(key, cell)
            self.quad(*pts, fc, roty(n, yaw), island=island)

    def tube(self, a, b, r, sides, cell, caps=False, r2=None, smooth=True, island=None):
        """Round tube (or frustum if r2 is given) from a to b. U wraps, V runs along."""
        r2 = r if r2 is None else r2
        axis = vsub(b, a)
        length = vlen(axis)
        d = vnorm(axis)
        side = vcross(d, (0, 1, 0))
        if vlen(side) < 0.1:
            side = vcross(d, (1, 0, 0))
        side = vnorm(side)
        up = vcross(side, d)
        island = island or self.new_island()
        circ = math.tau * max(r, r2)
        ring_a, ring_b, dirs = [], [], []
        for i in range(sides):
            t = math.tau * i / sides
            n = vadd(vmul(side, math.cos(t)), vmul(up, math.sin(t)))
            dirs.append(n)
            ring_a.append(self.bm.verts.new(B(vadd(a, vmul(n, r)))))
            ring_b.append(self.bm.verts.new(B(vadd(b, vmul(n, r2)))))
        for i in range(sides):
            j = (i + 1) % sides
            u0, u1 = circ * i / sides, circ * (i + 1) / sides
            mid = vnorm(vadd(dirs[i], dirs[j]))
            self._face([ring_a[i], ring_a[j], ring_b[j], ring_b[i]],
                       [(u0, 0), (u1, 0), (u1, length), (u0, length)], cell, island, mid, smooth)
        if caps:
            for ring, rr, n in ((ring_a, r, vmul(d, -1)), (ring_b, r2, d)):
                cap = self.new_island()
                uvs = [(rr + rr * math.cos(math.tau * i / sides), rr + rr * math.sin(math.tau * i / sides))
                       for i in range(sides)]
                f = self._face(list(ring), uvs, cell, cap, n)
                for e in f.edges:
                    e.smooth = False  # keep the rim crisp next to smooth sides

    def ring(self, c, axis, R, r, segs, cell, spokes=0):
        """Hand-wheel: a rim of short tubes around `axis`, plus optional spokes and hub."""
        side = vcross(axis, (0, 1, 0))
        if vlen(side) < 0.1:
            side = vcross(axis, (1, 0, 0))
        side = vnorm(side)
        up = vnorm(vcross(axis, side))
        pts = [vadd(c, vadd(vmul(side, R * math.cos(math.tau * i / segs)), vmul(up, R * math.sin(math.tau * i / segs))))
               for i in range(segs)]
        for i in range(segs):
            self.tube(pts[i], pts[(i + 1) % segs], r, 5, cell)
        for k in range(spokes):
            t = math.tau * k / spokes + 0.3
            self.tube(c, vadd(c, vadd(vmul(side, R * math.cos(t)), vmul(up, R * math.sin(t)))), r * 0.7, 4, cell)
        if spokes:
            self.tube(vadd(c, vmul(axis, -0.03)), vadd(c, vmul(axis, 0.03)), r * 1.8, 6, cell, caps=True)

    def solid(self, c, s, rot=(0.0, 0.0, 0.0)):
        """Collision box (Godot coords), optional rotation in degrees."""
        self.collide.append([round(x, 4) for x in (*c, *s, *rot)])


CELL_KEYS = {name: i for i, name in enumerate(CELL_NAMES)}
CELL_KEYS.update({f"decal{i}": 100 + i for i in range(4)})


# =========================================================================== pieces

def piece_floor():
    p = P("floor", "floor")
    p.grid((-1, 0, -1), (2, 0, 0), (0, 0, 2), 4, 4, "floor", (0, 1, 0))
    p.solid((0, -0.1, 0), (2, 0.2, 2))
    return p


def piece_ceiling():
    p = P("ceiling", "ceiling")
    p.grid((-1, 0, -1), (2, 0, 0), (0, 0, 2), 4, 4, "ceiling", (0, -1, 0))
    return p


def piece_wall():
    p = P("wall", "wall")
    p.grid((-1, H, T), (2, 0, 0), (0, -H, 0), 4, 6, "wall", (0, 0, 1))
    p.solid((0, H / 2, T / 2), (2, H, T))
    return p


def wall_with_opening(p, z, facing, half, top, island):
    """Wall face at depth z with a centred opening, UVs as if it were a whole wall."""
    sgn = 1 if facing > 0 else -1
    n = (0, 0, sgn)
    # Seen from the front, 'right' is +x when facing +z and -x when facing -z.
    def xr(x):
        return x * sgn
    left_w, right_w = 1 - half, 1 - half
    p.grid((xr(-1), H, z), (xr(left_w), 0, 0), (0, -H, 0), 1, 6, "wall", n, island, (0, 0))
    p.grid((xr(half), H, z), (xr(right_w), 0, 0), (0, -H, 0), 1, 6, "wall", n, island, (1 + half, 0))
    p.grid((xr(-half), H, z), (xr(2 * half), 0, 0), (0, -(H - top), 0), 3, 2, "wall", n, island, (left_w, 0))


def piece_doorway():
    half, top = 0.7, 2.2
    p = P("doorway", "wall")
    wall_with_opening(p, T, 1, half, top, p.new_island())
    lining = p.new_island()
    p.quad((-half, top, 0), (-half, top, T), (-half, 0, T), (-half, 0, 0), "olive", (1, 0, 0), lining)
    p.quad((half, top, T), (half, top, 0), (half, 0, 0), (half, 0, T), "olive", (-1, 0, 0), lining)
    p.quad((-half, top, 0), (half, top, 0), (half, top, T), (-half, top, T), "olive", (0, -1, 0), lining)
    for sx in (-1, 1):
        p.box((sx * (half + 0.06), (top + 0.12) / 2, T + 0.025), (0.12, top + 0.12, 0.05), "olive", skip=("back", "bottom"))
    p.box((0, top + 0.06, T + 0.025), (2 * half, 0.12, 0.05), "olive", skip=("back", "left", "right"))
    p.solid((-(1 + half) / 2, H / 2, T / 2), (1 - half, H, T))
    p.solid(((1 + half) / 2, H / 2, T / 2), (1 - half, H, T))
    p.solid((0, (H + top) / 2, T / 2), (2 * half, H - top, T))
    return p


def piece_blast_frame():
    """Heavy frame for a blast door, both faces (it sits once on the cell edge).
    1.36 m opening: the hazard posts stay clear of the side walls of a one-cell corridor."""
    half, top, post = 0.68, 2.35, 0.16
    p = P("blast_frame", "wall")
    wall_with_opening(p, T, 1, half, top, p.new_island())
    wall_with_opening(p, -T, -1, half, top, p.new_island())
    lining = p.new_island()
    p.quad((-half, top, -T), (-half, top, T), (-half, 0, T), (-half, 0, -T), "steel", (1, 0, 0), lining)
    p.quad((half, top, T), (half, top, -T), (half, 0, -T), (half, 0, T), "steel", (-1, 0, 0), lining)
    p.quad((-half, top, -T), (half, top, -T), (half, top, T), (-half, top, T), "steel", (0, -1, 0), lining)
    for sz in (-1, 1):
        z = sz * (T + 0.05)
        for sx in (-1, 1):
            p.box((sx * (half + post / 2), (top + 0.2) / 2, z), (post, top + 0.2, 0.1), "hazard",
                  skip=("bottom", "back" if sz > 0 else "front"))
        p.box((0, top + 0.1, z), (2 * half, 0.2, 0.1), "hazard", skip=("left", "right", "back" if sz > 0 else "front"))
        # Dogs (latch blocks) on the frame.
        for y in (0.5, 1.2, 1.9):
            p.box((-(half + 0.06), y, sz * (T + 0.12)), (0.07, 0.14, 0.06), "steel")
    p.solid((-(1 + half) / 2, H / 2, 0), (1 - half, H, 2 * T))
    p.solid(((1 + half) / 2, H / 2, 0), (1 - half, H, 2 * T))
    p.solid((0, (H + top) / 2, 0), (2 * half, H - top, 2 * T))
    p.anchors["leaf"] = (0, 0, 0)
    return p


def piece_blast_leaf():
    half, top, d = 0.67, 2.34, 0.07
    p = P("blast_leaf", "dynamic")
    p.quad((-half, top, d), (half, top, d), (half, 0, d), (-half, 0, d), "blastdoor", (0, 0, 1))
    p.quad((half, top, -d), (-half, top, -d), (-half, 0, -d), (half, 0, -d), "blastdoor", (0, 0, -1))
    edge = p.new_island()
    p.quad((-half, top, -d), (half, top, -d), (half, top, d), (-half, top, d), "steel", (0, 1, 0), edge)
    p.quad((-half, top, -d), (-half, top, d), (-half, 0, d), (-half, 0, -d), "steel", (-1, 0, 0), edge)
    p.quad((half, top, d), (half, top, -d), (half, 0, -d), (half, 0, d), "steel", (1, 0, 0), edge)
    for sz in (-1, 1):
        for y in (0.62, 1.78):
            p.box((0, y, sz * (d + 0.02)), (2 * half - 0.16, 0.1, 0.04), "olive", skip=("back" if sz > 0 else "front",))
        p.tube((0, 1.2, sz * d), (0, 1.2, sz * (d + 0.07)), 0.07, 8, "steel", caps=True)
    p.solid((0, top / 2, 0), (2 * half, top, 2 * d))
    p.anchors["wheel_front"] = (0, 1.2, d + 0.09)
    return p


def piece_blast_wheel():
    p = P("blast_wheel", "dynamic")
    p.ring((0, 0, 0), (0, 0, 1), 0.3, 0.024, 12, "yellow", spokes=3)
    return p


def piece_stairs():
    """Flight over two cells rising one storey (3 m) toward -z. It starts 0.35 m in from
    the bottom edge (z = +1.65) so a door on that edge swings clear, and tops out on the
    far edge (z = -2) level with the landing."""
    p = P("stairs", "stairs")
    steps, w, z_start = 12, 0.85, 1.65
    length = z_start + 2.0
    run, rise = length / steps, H / steps
    tread_isl, riser_isl = p.new_island(), p.new_island()
    for k in range(steps):
        z0 = z_start - k * run
        z1 = z0 - run
        y0, y1 = k * rise, (k + 1) * rise
        p.quad((-w, y1, z0), (w, y1, z0), (w, y0, z0), (-w, y0, z0), "concrete", (0, 0, 1), riser_isl, (0, k * rise))
        p.quad((-w, y1, z1), (w, y1, z1), (w, y1, z0), (-w, y1, z0), "concrete", (0, 1, 0), tread_isl, (0, k * run))
        # Steel nosing, 5 mm proud of the tread and riser so the faces never coincide.
        p.box((0, y1 - 0.015, z0 - 0.025), (2 * w - 0.01, 0.04, 0.06), "steel", skip=("bottom", "left", "right", "back"))
    ang = math.degrees(math.atan2(H, length))
    nrm = (0, math.cos(math.radians(ang)), math.sin(math.radians(ang)))
    mid_z = (z_start - 2.0) / 2
    p.solid((0, H / 2 - nrm[1] * 0.1, mid_z - nrm[2] * 0.1), (2 * w, 0.2, math.hypot(H, length)), (ang, 0, 0))
    return p


def piece_pillar():
    p = P("pillar", "pillar")
    # 0.32 m: faces sit 1 cm proud of the walls that meet it, so they never z-fight.
    p.box((0, H / 2, 0), (0.32, H, 0.32), "concrete", skip=("top", "bottom"))
    p.solid((0, H / 2, 0), (0.32, H, 0.32))
    return p


def piece_pipe_run():
    p = P("pipe_run", "wall_item")
    p.tube((-1, 2.6, T + 0.13), (1, 2.6, T + 0.13), 0.07, 8, "steel")
    p.tube((-1, 2.8, T + 0.3), (1, 2.8, T + 0.3), 0.045, 6, "steel")
    p.box((0, 2.66, T + 0.17), (0.06, 0.03, 0.34), "olive")
    p.box((0, 2.48, T + 0.13), (0.05, 0.05, 0.03), "olive")
    return p


def piece_pipe_drop():
    p = P("pipe_drop", "wall_item")
    p.tube((0, 2.6, T + 0.13), (0, 1.32, T + 0.13), 0.05, 8, "steel")
    p.box((0, 1.22, T + 0.13), (0.18, 0.2, 0.18), "olive")
    p.tube((0, 1.22, T + 0.22), (0, 1.22, T + 0.3), 0.022, 6, "steel")
    p.ring((0, 1.22, T + 0.31), (0, 0, 1), 0.12, 0.014, 10, "red", spokes=3)
    p.tube((0, 1.12, T + 0.13), (0, 0.4, T + 0.13), 0.04, 8, "steel")
    p.tube((0, 0.4, T + 0.13), (0, 0.0, T + 0.13), 0.06, 8, "steel", caps=False)
    return p


def piece_vent():
    p = P("vent", "wall_item")
    w, h, y = 0.7, 0.45, 2.35
    p.quad((-w / 2, y + h / 2, T + 0.005), (w / 2, y + h / 2, T + 0.005), (w / 2, y - h / 2, T + 0.005),
           (-w / 2, y - h / 2, T + 0.005), "rubber", (0, 0, 1))
    for sx in (-1, 1):
        p.box((sx * (w / 2 + 0.02), y, T + 0.03), (0.04, h + 0.08, 0.06), "olive", skip=("back",))
    for sy in (-1, 1):
        p.box((0, y + sy * (h / 2 + 0.02), T + 0.03), (w, 0.04, 0.06), "olive", skip=("back", "left", "right"))
    for k in range(5):
        yy = y - h / 2 + (k + 0.5) * h / 5
        p.quad((-w / 2, yy + 0.04, T + 0.02), (w / 2, yy + 0.04, T + 0.02), (w / 2, yy - 0.03, T + 0.07),
               (-w / 2, yy - 0.03, T + 0.07), "steel", (0, 0.6, 0.8))
    return p


def piece_cable_tray():
    """Ceiling cable tray, 2 m along x, hanging 0.25 m under the ceiling (origin = ceiling)."""
    p = P("cable_tray", "ceiling_item")
    y = -0.3
    p.box((0, y, 0), (2, 0.02, 0.3), "olive", skip=("left", "right"))
    for sz in (-1, 1):
        p.box((0, y + 0.05, sz * 0.15), (2, 0.1, 0.02), "olive", skip=("left", "right"))
    for sx in (-0.6, 0.6):
        p.tube((sx, 0, 0), (sx, y, 0), 0.012, 4, "steel")
    for k, (z, r) in enumerate(((-0.08, 0.022), (0.0, 0.018), (0.07, 0.026))):
        p.tube((-1, y + 0.01 + r, z), (1, y + 0.01 + r, z), r, 5, "rubber")
    return p


def piece_lamp_ceiling():
    p = P("lamp_ceiling", "lamp")
    p.tube((0, 0, 0), (0, -0.1, 0), 0.11, 10, "olive", caps=True)
    for i in range(4):
        a = math.tau * i / 4 + math.pi / 4
        o = (math.cos(a), 0, math.sin(a))
        p.tube(vadd((0, -0.1, 0), vmul(o, 0.085)), vadd((0, -0.33, 0), vmul(o, 0.06)), 0.007, 4, "olive")
    p.tube((-0.06, -0.33, 0), (0.06, -0.33, 0), 0.007, 4, "olive")
    p.tube((0, -0.33, -0.06), (0, -0.33, 0.06), 0.007, 4, "olive")
    p.anchors["bulb"] = (0, -0.25, 0)
    return p


def piece_lamp_wall():
    p = P("lamp_wall", "lamp")
    y = 2.25
    p.box((0, y + 0.05, T + 0.02), (0.12, 0.2, 0.04), "olive")
    p.tube((0, y + 0.12, T + 0.04), (0, y + 0.12, T + 0.22), 0.015, 5, "olive")
    p.tube((0, y + 0.13, T + 0.22), (0, y + 0.02, T + 0.22), 0.13, 10, "olive", r2=0.04)
    for i in range(4):
        a = math.tau * i / 4
        o = (math.cos(a), 0, math.sin(a))
        p.tube(vadd((0, y + 0.02, T + 0.22), vmul(o, 0.12)), (0, y - 0.1, T + 0.22), 0.006, 4, "olive")
    p.anchors["bulb"] = (0, y - 0.02, T + 0.22)
    return p


def piece_switch_plate():
    p = P("switch_plate", "wall_item")
    y = 1.3
    p.box((0, y, T + 0.02), (0.16, 0.26, 0.04), "olive", skip=("back",))
    p.box((0, y, T + 0.045), (0.05, 0.05, 0.02), "steel", skip=("back",))
    p.tube((0, y + 0.13, T + 0.02), (0, H, T + 0.02), 0.014, 5, "steel")
    p.anchors["lever"] = (0, y, T + 0.055)
    return p


def piece_switch_lever():
    p = P("switch_lever", "dynamic")
    p.box((0, 0.07, 0), (0.035, 0.14, 0.035), "yellow")
    p.box((0, 0.15, 0), (0.05, 0.04, 0.05), "yellow")
    return p


def piece_fuse_box():
    p = P("fuse_box", "wall_item")
    y = 1.55
    p.box((0, y, T + 0.08), (0.46, 0.62, 0.16), "olive", skip=("back",))
    p.box((0, y, T + 0.161), (0.005, 0.56, 0.002), "rubber", skip=("back",))
    p.quad((-0.12, y + 0.2, T + 0.163), (0.12, y + 0.2, T + 0.163), (0.12, y - 0.04, T + 0.163),
           (-0.12, y - 0.04, T + 0.163), "decal2", (0, 0, 1))
    p.box((0.17, y, T + 0.17), (0.03, 0.08, 0.02), "steel")
    # Conduits hug the wall (z < T + 0.06) so they pass behind any pipe run.
    p.tube((0.12, y + 0.31, T + 0.03), (0.12, H, T + 0.03), 0.02, 6, "steel")
    p.tube((-0.12, y + 0.31, T + 0.03), (-0.12, H, T + 0.03), 0.02, 6, "steel")
    p.solid((0, y, T + 0.08), (0.46, 0.62, 0.16))
    return p


def piece_shelf():
    """Steel shelving unit with stock on it. Origin: floor centre; back at z = -0.225."""
    p = P("shelf")
    w, d, h = 1.0, 0.45, 1.9
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (w / 2 - 0.02), h / 2, sz * (d / 2 - 0.02)), (0.04, h, 0.04), "olive", skip=("bottom",))
    levels = (0.12, 0.62, 1.12, 1.62)
    for y in levels:
        p.box((0, y, 0), (w - 0.012, 0.03, d - 0.012), "olive", skip=())
    rng = random.Random(11)
    for y in levels:
        x = -w / 2 + 0.06
        while x < w / 2 - 0.15:
            kind = rng.random()
            if kind < 0.45:
                bw, bh, bd = rng.uniform(0.18, 0.3), rng.uniform(0.15, 0.32), rng.uniform(0.2, 0.34)
                p.box((x + bw / 2, y + 0.015 + bh / 2, rng.uniform(-0.04, 0.04)), (bw, bh, bd), "crate",
                      yaw=rng.uniform(-0.1, 0.1), skip=("bottom",))
                x += bw + rng.uniform(0.02, 0.08)
            elif kind < 0.8:
                for k in range(rng.randint(2, 3)):
                    cx = x + 0.05 + k * 0.1
                    if cx > w / 2 - 0.06:
                        break
                    p.tube((cx, y + 0.015, 0.05), (cx, y + 0.17, 0.05), 0.045, 6,
                           rng.choice(["steel", "red", "olive"]), caps=True)
                x += 0.32
            else:
                x += rng.uniform(0.1, 0.25)
    p.solid((0, h / 2, 0), (w, h, d))
    return p


def piece_bunk():
    """Two-high bunk, 0.95 x 2.0 m. Origin floor centre, long side along z."""
    p = P("bunk")
    w, l, h = 0.95, 2.0, 1.65
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (w / 2 - 0.025), h / 2, sz * (l / 2 - 0.025)), (0.05, h, 0.05), "olive", skip=("bottom",))
    for y in (0.3, 1.2):
        for sx in (-1, 1):
            p.box((sx * (w / 2 - 0.025), y, 0), (0.045, 0.08, l - 0.05), "olive", skip=("front", "back"))
        for sz in (-1, 1):
            p.box((0, y, sz * (l / 2 - 0.025)), (w - 0.05, 0.08, 0.045), "olive", skip=("left", "right"))
        p.box((0, y + 0.1, 0), (w - 0.1, 0.13, l - 0.1), "fabric", skip=("bottom",))
        p.box((0, y + 0.21, -(l / 2 - 0.25)), (w - 0.3, 0.09, 0.32), "fabric", skip=("bottom",))
    p.box((0, h - 0.05, -(l / 2 - 0.025)), (w - 0.05, 0.05, 0.04), "olive")
    for k in range(4):
        p.tube((w / 2 - 0.02, 0.45 + k * 0.25, 0.25), (w / 2 + 0.03, 0.45 + k * 0.25, 0.25), 0.012, 4, "olive")
        p.tube((w / 2 + 0.03, 0.45 + k * 0.25, 0.25), (w / 2 + 0.03, 0.45 + k * 0.25, 0.6), 0.012, 4, "olive")
    p.solid((0, h / 2, 0), (w, h, l))
    return p


def piece_locker():
    p = P("locker")
    w, h, d = 0.5, 1.9, 0.5
    p.box((0, h / 2, 0), (w, h, d), "olive", skip=("bottom",))
    p.box((0, h / 2, d / 2 + 0.002), (0.006, h - 0.1, 0.004), "rubber", skip=("back",))
    for y in (h - 0.18, 0.22):
        for k in range(3):
            p.box((0.12, y + k * 0.035, d / 2 + 0.003), (0.12, 0.012, 0.004), "rubber", skip=("back",))
    p.box((0.05, h * 0.52, d / 2 + 0.02), (0.025, 0.12, 0.03), "steel")
    p.solid((0, h / 2, 0), (w, h, d))
    return p


def piece_crate(name="crate", s=0.8):
    p = P(name)
    p.box((0, s / 2, 0), (s, s, s), "crate", skip=("bottom",))
    p.solid((0, s / 2, 0), (s, s, s))
    return p


def piece_drum():
    p = P("drum")
    r, h = 0.29, 0.88
    p.tube((0, 0, 0), (0, h, 0), r, 12, "red", caps=True)
    for y in (0.3, 0.6):
        p.tube((0, y - 0.015, 0), (0, y + 0.015, 0), r + 0.012, 12, "red")
    p.tube((0.12, h, 0.08), (0.12, h + 0.02, 0.08), 0.03, 6, "steel", caps=True)
    p.solid((0, h / 2, 0), (2 * r, h, 2 * r))
    return p


def piece_generator():
    """Diesel generator on a skid, 1.9 x 0.9 m. Exhaust runs up to a 3 m ceiling."""
    p = P("generator")
    p.box((0, 0.06, 0), (1.9, 0.12, 0.9), "steel", skip=("bottom",))
    p.box((-0.25, 0.47, 0), (0.95, 0.7, 0.7), "machine", skip=("bottom",))
    p.box((-0.25, 0.86, 0), (0.75, 0.08, 0.5), "machine", skip=("bottom",))
    for k in range(4):
        p.tube((-0.55 + k * 0.2, 0.9, 0.12), (-0.55 + k * 0.2, 0.96, 0.12), 0.04, 6, "steel", caps=True)
    p.box((-0.84, 0.52, 0), (0.18, 0.8, 0.84), "steel", skip=("bottom",))
    for k in range(7):
        p.box((-0.935, 0.2 + k * 0.1, 0), (0.01, 0.05, 0.74), "rubber", skip=("back", "bottom", "right"))
    p.tube((0.3, 0.48, 0), (0.88, 0.48, 0), 0.3, 10, "machine", caps=True)
    p.tube((0.22, 0.48, 0), (0.3, 0.48, 0), 0.36, 10, "steel", caps=True)
    for k in range(6):
        x = 0.38 + k * 0.08
        p.tube((x, 0.48, 0), (x + 0.02, 0.48, 0), 0.31, 10, "steel")
    p.box((0.55, 1.0, -0.2), (0.42, 0.34, 0.24), "machine", skip=("bottom",))
    p.quad((0.4, 1.12, -0.079), (0.52, 1.12, -0.079), (0.52, 1.0, -0.079), (0.4, 1.0, -0.079), "decal0", (0, 0, 1))
    p.quad((0.58, 1.12, -0.079), (0.7, 1.12, -0.079), (0.7, 1.0, -0.079), (0.58, 1.0, -0.079), "decal0", (0, 0, 1))
    p.quad((-0.12, 0.72, 0.352), (0.12, 0.72, 0.352), (0.12, 0.48, 0.352), (-0.12, 0.48, 0.352), "decal1", (0, 0, 1))
    p.tube((-0.1, 0.9, -0.2), (-0.1, 1.4, -0.2), 0.06, 8, "steel")
    p.tube((-0.1, 1.4, -0.2), (-0.1, 1.55, -0.35), 0.06, 8, "steel")
    p.tube((-0.1, 1.55, -0.35), (-0.1, 3.0, -0.35), 0.06, 8, "steel")
    p.tube((-0.1, 1.9, -0.35), (-0.1, 2.2, -0.35), 0.085, 8, "rubber", caps=True)
    p.tube((-0.6, 0.2, 0.36), (-0.6, 0.05, 0.6), 0.02, 5, "rubber")
    p.solid((0, 0.55, 0), (1.9, 1.1, 0.9))
    p.anchors["gauge_a"] = (0.46, 1.06, -0.075)
    p.anchors["gauge_b"] = (0.64, 1.06, -0.075)
    return p


def piece_workbench():
    """Workbench 1.8 x 0.8 m with a pegboard. Origin floor centre; back at z = -0.4."""
    p = P("workbench")
    w, d, y = 1.8, 0.8, 0.9
    p.box((0, y, 0), (w, 0.06, d), "wood", skip=("bottom",))
    p.box((0, 0.25, 0), (w - 0.1, 0.03, d - 0.1), "wood", skip=("bottom",))
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (w / 2 - 0.05), (y - 0.03) / 2, sz * (d / 2 - 0.05)), (0.06, y - 0.03, 0.06), "olive", skip=("bottom", "top"))
    p.box((0, y + 0.55, -d / 2 + 0.02), (w, 1.0, 0.03), "wood", skip=("back",))
    p.box((0.6, y + 0.08, d / 2 - 0.12), (0.2, 0.1, 0.12), "steel", skip=("bottom",))
    p.box((0.6, y + 0.08, d / 2 + 0.02), (0.16, 0.08, 0.06), "steel", skip=("back",))
    p.tube((0.6, y + 0.06, d / 2 + 0.05), (0.6, y + 0.06, d / 2 + 0.17), 0.01, 4, "steel")
    rng = random.Random(5)
    for k in range(7):
        x = -0.75 + k * 0.22
        L = rng.uniform(0.18, 0.34)
        p.box((x, y + 0.9 - L / 2, -d / 2 + 0.05), (0.035, L, 0.015), rng.choice(["steel", "red", "rubber"]), skip=("back",))
    p.box((-0.45, y + 0.07, 0.05), (0.5, 0.08, 0.3), "olive", skip=("bottom",))
    p.solid((0, y / 2 + 0.02, 0), (w, y + 0.04, d))
    return p


def piece_table():
    p = P("table")
    w, d, y = 1.2, 0.8, 0.74
    p.box((0, y, 0), (w, 0.05, d), "wood", skip=("bottom",))
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (w / 2 - 0.06), y / 2, sz * (d / 2 - 0.06)), (0.04, y, 0.04), "steel", skip=("bottom", "top"))
    p.solid((0, y / 2, 0), (w, y + 0.03, d))
    return p


def piece_chair():
    p = P("chair")
    s, y = 0.42, 0.45
    p.box((0, y, 0), (s, 0.04, s), "wood", skip=("bottom",))
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (s / 2 - 0.03), y / 2, sz * (s / 2 - 0.03)), (0.03, y, 0.03), "steel", skip=("bottom", "top"))
        p.box((sx * (s / 2 - 0.03), y + 0.02 + 0.21, -(s / 2 - 0.03)), (0.03, 0.42, 0.03), "steel", skip=("bottom",))
    p.box((0, y + 0.33, -(s / 2 - 0.03)), (s, 0.16, 0.025), "wood", skip=("bottom",))
    p.solid((0, y / 2, 0), (s, y, s))
    return p


def piece_water_tank():
    p = P("water_tank")
    r, h0, h1 = 0.5, 0.25, 1.85
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * 0.3, h0 / 2, sz * 0.3), (0.06, h0, 0.06), "olive", skip=("bottom", "top"))
    p.tube((0, h0, 0), (0, h1, 0), r, 12, "steel", caps=True)
    for y in (0.6, 1.2, 1.7):
        p.tube((0, y - 0.02, 0), (0, y + 0.02, 0), r + 0.015, 12, "olive")
    p.box((0, (h0 + h1) / 2, r + 0.01), (0.05, h1 - h0 - 0.4, 0.02), "rubber", skip=("back",))
    p.tube((0.0, 0.4, r - 0.05), (0.0, 0.4, r + 0.25), 0.04, 8, "steel")
    p.box((0, 0.4, r + 0.3), (0.12, 0.12, 0.12), "olive")
    p.ring((0, 0.4, r + 0.37), (0, 0, 1), 0.1, 0.012, 10, "red", spokes=3)
    p.tube((0, h1, 0), (0, H, 0), 0.05, 8, "steel")
    p.solid((0, h1 / 2, 0), (2 * r, h1, 2 * r))
    return p


def piece_air_filter():
    p = P("air_filter", "wall_item")
    y, w, h, d = 1.95, 0.9, 0.7, 0.35
    p.box((0, y, T + d / 2), (w, h, d), "machine", skip=("back",))
    fc = (-0.15, y, T + d + 0.005)
    p.quad((fc[0] - 0.24, y + 0.24, fc[2]), (fc[0] + 0.24, y + 0.24, fc[2]), (fc[0] + 0.24, y - 0.24, fc[2]),
           (fc[0] - 0.24, y - 0.24, fc[2]), "rubber", (0, 0, 1))
    p.ring((fc[0], y, fc[2] + 0.02), (0, 0, 1), 0.22, 0.015, 12, "steel", spokes=4)
    p.quad((0.2, y + 0.2, T + d + 0.004), (0.4, y + 0.2, T + d + 0.004), (0.4, y, T + d + 0.004),
           (0.2, y, T + d + 0.004), "decal3", (0, 0, 1))
    p.box((0.3, y - 0.2, T + d + 0.03), (0.22, 0.12, 0.06), "yellow")
    p.box((0, y + h / 2 + (H - y - h / 2) / 2, T + 0.16), (0.3, H - y - h / 2, 0.3), "steel", skip=("back", "top"))
    p.solid((0, y, T + d / 2), (w, h, d))
    return p


PIECES = [
    piece_floor, piece_ceiling, piece_wall, piece_doorway, piece_blast_frame, piece_blast_leaf,
    piece_blast_wheel, piece_stairs, piece_pillar, piece_pipe_run, piece_pipe_drop, piece_vent,
    piece_cable_tray, piece_lamp_ceiling, piece_lamp_wall, piece_switch_plate, piece_switch_lever,
    piece_fuse_box, piece_shelf, piece_bunk, piece_locker, piece_crate,
    lambda: piece_crate("crate_small", 0.5), piece_drum, piece_generator, piece_workbench,
    piece_table, piece_chair, piece_water_tank, piece_air_filter,
]


# =========================================================================== finishing

def atlas_uvs(p):
    """Map every island's metre UVs into its atlas cell."""
    bm = p.bm
    islands = {}
    for f in bm.faces:
        islands.setdefault(f[p.isl_l], []).append(f)
    rng = random.Random(p.name)
    for isl, faces in sorted(islands.items()):
        key = faces[0][p.cell_l]
        if key >= 100:
            cx, cy, _, _, _, _ = CELLS["decals"]
            sub = key - 100
            rect = (cx * CELL_PX + GUTTER + (sub % 2) * USE_PX / 2, cy * CELL_PX + GUTTER + (sub // 2) * USE_PX / 2, USE_PX / 2)
            mode, size = "fill", (1.0, 1.0)
        else:
            name = CELL_NAMES[key]
            cx, cy, size, mode, _, _ = CELLS[name]
            rect = (cx * CELL_PX + GUTTER, cy * CELL_PX + GUTTER, USE_PX)
        us = [l[p.uv].uv[0] for f in faces for l in f.loops]
        vs = [l[p.uv].uv[1] for f in faces for l in f.loops]
        u0, u1, v0, v1 = min(us), max(us), min(vs), max(vs)
        w, h = max(u1 - u0, 1e-6), max(v1 - v0, 1e-6)
        if mode == "fill":
            su, sv, ou, ov = 1.0 / w, 1.0 / h, 0.0, 0.0
        else:
            s = min(1.0, size[0] / w, size[1] / h)
            su, sv = s / size[0], s / size[1]
            ou = rng.uniform(0, 1 - w * su) if w * su < 0.999 else 0.0
            ov = rng.uniform(0, 1 - h * sv) if h * sv < 0.999 else 0.0
        for f in faces:
            for l in f.loops:
                u, v = l[p.uv].uv
                cu = min(max((u - u0) * su + ou, 0.0), 1.0)
                cv = min(max((v - v0) * sv + ov, 0.0), 1.0)
                px = rect[0] + cu * rect[2]
                py = rect[1] + cv * rect[2]
                l[p.uv].uv = (px / ATLAS_PX, 1.0 - py / ATLAS_PX)


def make_materials():
    mats = []
    for name, colour in (("kit", (0.6, 0.6, 0.6, 1)), ("kit_metal", (0.5, 0.5, 0.55, 1))):
        m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
        m.diffuse_color = colour
        mats.append(m)
    return mats


def to_object(p, mats):
    atlas_uvs(p)
    for f in p.bm.faces:
        key = f[p.cell_l]
        metal = True if key >= 100 else CELLS[CELL_NAMES[key]][4]
        f.material_index = 1 if metal else 0
    me = bpy.data.meshes.new(p.name)
    p.bm.to_mesh(me)
    p.bm.free()
    me.materials.append(mats[0])
    me.materials.append(mats[1])
    obj = bpy.data.objects.new(p.name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def bake_ao(objs):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 48
    sc.render.bake.target = "VERTEX_COLORS"
    world = sc.world or bpy.data.worlds.new("w")
    sc.world = world
    world.light_settings.distance = 0.45
    for obj in objs:
        me = obj.data
        col = me.color_attributes.new("AO", "FLOAT_COLOR", "CORNER")
        me.color_attributes.active_color = col
        for o in objs:
            o.hide_render = o is not obj
            o.select_set(o is obj)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.bake(type="AO")
        ao_uv = me.uv_layers.new(name="AO")
        for i, loop_col in enumerate(col.data):
            a = loop_col.color[0]
            ao_uv.data[i].uv = (0.4 + 0.6 * a, 0.0)
        me.color_attributes.remove(col)
    for o in objs:
        o.hide_render = False


def manifest_entry(p, obj):
    pts = [G(v.co) for v in obj.data.vertices]
    lo = [min(c[i] for c in pts) for i in range(3)]
    hi = [max(c[i] for c in pts) for i in range(3)]
    tris = sum(len(poly.vertices) - 2 for poly in obj.data.polygons)
    return {
        "kind": p.kind,
        "bounds": [round(x, 4) for x in lo + [hi[i] - lo[i] for i in range(3)]],
        "collide": p.collide,
        "anchors": {k: [round(x, 4) for x in v] for k, v in p.anchors.items()},
        "tris": tris,
    }


def build_pieces():
    pslib.reset_scene()
    mats = make_materials()
    built = []
    for fn in PIECES:
        p = fn()
        built.append((p.name, p.kind, p.collide, p.anchors, to_object(p, mats), p))
    objs = [b[4] for b in built]
    bake_ao(objs)
    manifest = {"version": 1, "grid": 2.0, "storey": H, "half_wall": T, "pieces": {}}
    for name, kind, collide, anchors, obj, p in built:
        manifest["pieces"][name] = manifest_entry(p, obj)
        print(f"  {name:14s} {manifest['pieces'][name]['tris']:4d} tris")
    for o in bpy.context.scene.objects:
        o.select_set(o in objs)
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "bunker_kit.glb")
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_texcoords=True, export_normals=True, export_materials="EXPORT",
        export_vertex_color="NONE", export_animations=False, export_cameras=False, export_lights=False)
    with open(os.path.join(OUT, "bunker_kit.json"), "w") as fh:
        json.dump(manifest, fh, indent=1)
    print("pieces ->", path)


def main(args):
    if not args or "atlas" in args:
        build_atlas()
    if not args or "pieces" in args:
        build_pieces()


if __name__ == "__main__":
    a = sys.argv[1:]
    if "--" in a:
        a = a[a.index("--") + 1:]
    main(a)
