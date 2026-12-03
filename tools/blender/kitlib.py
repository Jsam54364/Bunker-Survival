"""Shared machinery for kit scripts: modelling helpers (class P), atlas UV packing, Cycles
AO bake, glb + manifest export, and atlas baking with condition variants.

A kit is described by a Kit: its name, output folder and atlas cells. Kit scripts define
cells and piece functions, then call kit.main(sys.argv args).

Coordinates: pieces are modelled in Godot space (x right, y up, +z toward the viewer /
into the room) and converted for Blender. Cells: 4 x 4 per 1024 px atlas, 256 px each
with an 8 px gutter. Variants: clean, rusted, and water (rusted + water damage).
"""
import json
import math
import os
import random

import pslib
import bpy
import bmesh
import numpy as np
from mathutils import Vector
from PIL import Image

ATLAS_PX = 1024
CELL_PX = 256
GUTTER = 8
USE_PX = CELL_PX - 2 * GUTTER
VARIANTS = ("clean", "rusted", "water")
T = 0.15   # half wall thickness
H = 3.0    # storey height


class Kit:
    """cells: name -> (column, row, world size (w, h) m, mode "tile"|"fill", metal, fn(nb, r, size)
    or None for drawn sheets). `drawn` maps such names to fn(r, px) -> float sRGB array."""

    def __init__(self, name, cells, drawn=None, grid=4, fine=None):
        self.name = name
        self.grid = grid                       # cells per atlas side: 4 (256 px) or 8 (128 px)
        self.cell_px = ATLAS_PX // grid
        self.gutter = GUTTER if grid == 4 else 4
        self.use_px = self.cell_px - 2 * self.gutter
        self.fine = fine or {}                 # cell -> k: the game draws it with k x finer texels
        self.out = os.path.join(pslib.ROOT, "assets", "kit", name)
        self.cells = cells
        self.names = list(cells)
        self.keys = {n: i for i, n in enumerate(self.names)}
        self.drawn = drawn or {}
        self.decal_cells = {}   # "<cell>:<n>" -> (cell name, quadrant)

    def key(self, cell):
        if isinstance(cell, int):
            return cell
        if ":" in cell:
            base, q = cell.split(":")
            return 100 + self.keys[base] * 4 + int(q)
        return self.keys[cell]

    def is_metal(self, key):
        name = self.names[(key - 100) // 4] if key >= 100 else self.names[key]
        return self.cells[name][4]

    # ------------------------------------------------------------------ atlas
    def build_atlas(self):
        os.makedirs(self.out, exist_ok=True)
        atlases = {v: np.zeros((ATLAS_PX, ATLAS_PX, 3), np.uint8) for v in VARIANTS}
        for name, (cx, cy, size, mode, metal, fn) in self.cells.items():
            for variant in ("clean", "rusted"):
                r = 0.0 if variant == "clean" else 1.0
                if fn is None:
                    rgb = self.drawn[name](r, self.use_px)
                else:
                    rgb = pslib.bake_array(lambda nb, fn=fn, size=size, r=r: fn(nb, r, size), size=self.use_px)
                # Grime goes on at full detail; the game shows it on a fixed world-space
                # texel grid (shaders/ps2_common.gdshaderinc: ps2_texel), averaging and
                # posterising each texel there, so the bake stays unreduced.
                seed = sum(map(ord, self.name + name))
                drawn = fn is None
                img = pslib.grunge(rgb, seed + int(r * 7), amount=(0.55 if drawn else 1.0) + 0.35 * r)
                outs = {variant: img}
                if variant == "rusted":
                    outs["water"] = water_damage(img, name, mode)
                for v, img in outs.items():
                    tiles = mode == "tile"
                    img8 = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
                    img8 = pslib.pad(img8, self.gutter, wrap_x=tiles, wrap_y=tiles and name != "wall")
                    cp = self.cell_px
                    atlases[v][cy * cp:(cy + 1) * cp, cx * cp:(cx + 1) * cp] = img8
            print(f"  {self.name}: {name}")
        for v, a in atlases.items():
            print("atlas ->", pslib.save_rgb(os.path.join(self.out, f"kit_{self.name}_{v}.png"), a))

    # ------------------------------------------------------------------ pieces
    def build_pieces(self, piece_fns):
        pslib.reset_scene()
        mats = make_materials()
        built = []
        for fn in piece_fns:
            p = fn()
            built.append((p, to_object(self, p, mats)))
        objs = [b[1] for b in built]
        bake_ao(objs)
        manifest = {"version": 1, "kit": self.name, "grid": 2.0, "storey": H, "half_wall": T,
                    "cell_px": self.cell_px, "gutter_px": self.gutter, "pieces": {},
                    "fine": [{"rect": [self.cells[n][0] * self.cell_px, self.cells[n][1] * self.cell_px,
                                       (self.cells[n][0] + 1) * self.cell_px, (self.cells[n][1] + 1) * self.cell_px], "k": k}
                             for n, k in self.fine.items()]}
        for p, obj in built:
            manifest["pieces"][p.name] = manifest_entry(p, obj)
            print(f"  {p.name:16s} {manifest['pieces'][p.name]['tris']:4d} tris")
        for o in bpy.context.scene.objects:
            o.select_set(o in objs)
        os.makedirs(self.out, exist_ok=True)
        path = os.path.join(self.out, f"{self.name}_kit.glb")
        bpy.ops.export_scene.gltf(
            filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
            export_texcoords=True, export_normals=True, export_materials="EXPORT",
            export_vertex_color="NONE", export_animations=False, export_cameras=False, export_lights=False)
        with open(os.path.join(self.out, f"{self.name}_kit.json"), "w") as fh:
            json.dump(manifest, fh, indent=1)
        print("pieces ->", path)

    def main(self, args, piece_fns):
        if not args or "atlas" in args:
            self.build_atlas()
        if not args or "pieces" in args:
            self.build_pieces(piece_fns)


def smooth_noise(h, w, cells, seed):
    rng = np.random.default_rng(seed)
    small = Image.fromarray((rng.random((cells, cells)) * 255).astype(np.uint8), "L")
    return np.asarray(small.resize((w, h), Image.Resampling.BICUBIC), np.float32) / 255.0


def water_damage(rgb, name, mode):
    """Water-damaged variant from the rusted bake: darker and colder, damp blotches with a
    green-black bloom, and on walls a tide line where standing water reached (0.35 m)."""
    h, w = rgb.shape[:2]
    lum = rgb.mean(axis=2, keepdims=True)
    out = rgb * 0.74 + lum * 0.1 + np.array([0.0, 0.012, 0.01], np.float32)
    seed = sum(map(ord, name))
    damp = np.clip((smooth_noise(h, w, 9, seed) - 0.45) * 2.5, 0, 1)[..., None]
    if mode == "tile":
        # make the blotches tile: blend with a half-shifted copy near the edges
        shifted = np.roll(np.roll(damp, h // 2, 0), w // 2, 1)
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        edge = np.minimum(np.minimum(xx, w - 1 - xx), np.minimum(yy, h - 1 - yy))[..., None] / (w * 0.25)
        k = np.clip(edge, 0, 1)
        damp = damp * k + shifted * (1 - k)
    bloom = np.clip((smooth_noise(h, w, 31, seed + 1) - 0.55) * 3.0, 0, 1)[..., None] * damp
    out = out * (1 - 0.3 * damp) + np.array([0.09, 0.11, 0.08], np.float32) * 0.3 * damp
    out = out * (1 - 0.5 * bloom) + np.array([0.08, 0.12, 0.06], np.float32) * 0.5 * bloom
    if name == "wall":
        rows = np.arange(h, dtype=np.float32)[:, None, None] / (h - 1)   # 0 top .. 1 floor
        line = 1.0 - 0.35 / 3.0
        below = (rows > line).astype(np.float32)
        out = out * (1 - 0.35 * below) + np.array([0.12, 0.11, 0.08], np.float32) * 0.35 * below
        band = np.exp(-((rows - line) * h / 2.0) ** 2)
        out = out * (1 - 0.6 * band) + np.array([0.2, 0.15, 0.08], np.float32) * 0.6 * band
    return np.clip(out, 0, 1)


# =========================================================================== modelling

def scale_piece(p, s):
    """Scale a modelled piece about its origin, UVs (metres) included, so textures keep
    their real-world size. Collision boxes and anchors too."""
    for v in p.bm.verts:
        v.co *= s
    for f in p.bm.faces:
        for l in f.loops:
            l[p.uv].uv = (l[p.uv].uv[0] * s, l[p.uv].uv[1] * s)
    p.collide = [[x * s for x in c[:6]] + list(c[6:]) for c in p.collide]
    p.anchors = {k: tuple(x * s for x in v) for k, v in p.anchors.items()}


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

    def __init__(self, kit, name, kind="prop"):
        self.kit = kit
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
        f[self.cell_l] = self.kit.key(cell)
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

    def rbox(self, c, s, rot, cell, skip=()):
        """Box at centre c, size s, turned by Euler angles rot = (x, y, z) degrees
        (applied z, then x, then y). For rubble, fallen beams and other tilted things."""
        rx, ry, rz = (math.radians(v) for v in rot)

        def turn(p):
            x, y, z = p
            x, y = x * math.cos(rz) - y * math.sin(rz), x * math.sin(rz) + y * math.cos(rz)
            y, z = y * math.cos(rx) - z * math.sin(rx), y * math.sin(rx) + z * math.cos(rx)
            x, z = x * math.cos(ry) + z * math.sin(ry), -x * math.sin(ry) + z * math.cos(ry)
            return (x, y, z)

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
            self.quad(*[vadd(c, turn(q)) for q in (a, b, cc, d)], cell, turn(n))

    def tube(self, a, b, r, sides, cell, caps=False, r2=None, smooth=True, island=None, double=False):
        """Round tube (or frustum if r2 is given) from a to b. U wraps, V runs along.
        double: also face inwards (open shells you can see into, like a lamp shade)."""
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
        if double:
            inner_a = [self.bm.verts.new(v.co.copy()) for v in ring_a]
            inner_b = [self.bm.verts.new(v.co.copy()) for v in ring_b]
            isl2 = self.new_island()
            for i in range(sides):
                j = (i + 1) % sides
                u0, u1 = circ * i / sides, circ * (i + 1) / sides
                mid = vnorm(vadd(dirs[i], dirs[j]))
                self._face([inner_a[j], inner_a[i], inner_b[i], inner_b[j]],
                           [(u1, 0), (u0, 0), (u0, length), (u1, length)], cell, isl2, vmul(mid, -1), smooth)
        if caps:
            for ring, rr, n in ((ring_a, r, vmul(d, -1)), (ring_b, r2, d)):
                cap = self.new_island()
                uvs = [(rr + rr * math.cos(math.tau * i / sides), rr + rr * math.sin(math.tau * i / sides))
                       for i in range(sides)]
                f = self._face(list(ring), uvs, cell, cap, n)
                for e in f.edges:
                    e.smooth = False  # keep the rim crisp next to smooth sides

    def pipe(self, pts, r, sides, cell, caps=(False, False), bend=None, flanges=False, island_len=None):
        """A pipe swept along the polyline `pts` with rounded bends (radius `bend`, default
        2.5 r), so corners never open up. One UV island: u round, v along, in metres.
        caps: close (start, end). flanges: a collar at each bend."""
        bend = 2.5 * r if bend is None else bend
        path = [pts[0]]
        corners = []
        for i in range(1, len(pts) - 1):
            if bend <= 0:   # dense paths (coils): plain mitred corners
                path.append(pts[i])
                continue
            p0, p1, p2 = pts[i - 1], pts[i], pts[i + 1]
            d0 = vnorm(vsub(p1, p0))
            d1 = vnorm(vsub(p2, p1))
            cosang = max(-1.0, min(1.0, d0[0] * d1[0] + d0[1] * d1[1] + d0[2] * d1[2]))
            ang = math.acos(cosang)
            if ang < 1e-3:
                path.append(p1)
                continue
            t = min(bend * math.tan(ang / 2), vlen(vsub(p1, p0)) * 0.45, vlen(vsub(p2, p1)) * 0.45)
            a = vsub(p1, vmul(d0, t))
            b = vadd(p1, vmul(d1, t))
            k = max(2, int(math.ceil(ang / (math.pi / 8))))
            for j in range(k + 1):
                u = j / k
                q = vadd(vadd(vmul(a, (1 - u) ** 2), vmul(p1, 2 * (1 - u) * u)), vmul(b, u * u))
                path.append(q)
            corners.append((p1, vnorm(vadd(d0, d1))))
        path.append(pts[-1])
        clean = [path[0]]
        for q in path[1:]:
            if vlen(vsub(q, clean[-1])) > 1e-4:
                clean.append(q)
        path = clean
        n = len(path)
        segs = [vnorm(vsub(path[i + 1], path[i])) for i in range(n - 1)]
        tans = [segs[0]] + [vnorm(vadd(segs[i - 1], segs[i])) for i in range(1, n - 1)] + [segs[-1]]
        side = vcross(tans[0], (0, 1, 0))
        if vlen(side) < 0.1:
            side = vcross(tans[0], (1, 0, 0))
        side = vnorm(side)
        island = self.new_island()
        circ = math.tau * r
        rings, along, dist = [], [], 0.0
        for i in range(n):
            t = tans[i]
            side = vsub(side, vmul(t, side[0] * t[0] + side[1] * t[1] + side[2] * t[2]))
            side = vnorm(side)
            up = vcross(side, t)
            scale = 1.0
            if 0 < i < n - 1:
                c = segs[i - 1][0] * segs[i][0] + segs[i - 1][1] * segs[i][1] + segs[i - 1][2] * segs[i][2]
                scale = 1.0 / max(math.cos(math.acos(max(-1.0, min(1.0, c))) / 2), 0.5)
            if i > 0:
                dist += vlen(vsub(path[i], path[i - 1]))
            along.append(dist)
            ring = []
            for k in range(sides):
                a = math.tau * k / sides
                nrm = vadd(vmul(side, math.cos(a)), vmul(up, math.sin(a)))
                ring.append((self.bm.verts.new(B(vadd(path[i], vmul(nrm, r * scale)))), nrm))
            rings.append(ring)
        start = 0.0
        for i in range(n - 1):
            if island_len and along[i] - start > island_len:   # long pipes: a new texture window
                island, start = self.new_island(), along[i]
            for k in range(sides):
                j = (k + 1) % sides
                u0, u1 = circ * k / sides, circ * (k + 1) / sides
                mid = vnorm(vadd(rings[i][k][1], rings[i][j][1]))
                self._face([rings[i][k][0], rings[i][j][0], rings[i + 1][j][0], rings[i + 1][k][0]],
                           [(u0, along[i]), (u1, along[i]), (u1, along[i + 1]), (u0, along[i + 1])],
                           cell, island, mid, True)
        for end, ring, d in ((0, rings[0], vmul(tans[0], -1)), (1, rings[-1], tans[-1])):
            if caps[end]:
                cap = self.new_island()
                uvs = [(r + r * math.cos(math.tau * k / sides), r + r * math.sin(math.tau * k / sides)) for k in range(sides)]
                f = self._face([v for v, _ in ring], uvs, cell, cap, d)
                for e in f.edges:
                    e.smooth = False
        if flanges:
            for c, d in corners:
                self.tube(vsub(c, vmul(d, 0.012)), vadd(c, vmul(d, 0.012)), r * 1.35, sides, cell, caps=True)

    def lathe(self, prof, sides, cells, c=(0.0, 0.0, 0.0), phase=0.0, join=True):
        """Revolve a profile [(r, y), ...] about the vertical axis through c. Walk the
        profile with the outside on your right (bottom centre -> out -> up -> in at the
        top) and faces point outwards. cells: one cell for every band or a list with one
        per band. Bands have their own vertices, so they meet at hard edges; r = 0 closes to
        a point. UVs: u round, v from the top of the profile down (labels read upright), in
        metres; with `join`, neighbouring bands of the same cell share one UV island (a label
        spanning several bands is drawn once across all of them)."""
        if isinstance(cells, str):
            cells = [cells] * (len(prof) - 1)
        total = sum(math.hypot(prof[j + 1][0] - prof[j][0], prof[j + 1][1] - prof[j][1]) for j in range(len(prof) - 1))
        v_at = 0.0
        last_cell, island = None, None
        for j in range(len(prof) - 1):
            (r0, y0), (r1, y1) = prof[j], prof[j + 1]
            dr, dy = r1 - r0, y1 - y0
            seg = math.hypot(dr, dy)
            if seg < 1e-6:
                continue
            n2 = (dy / seg, -dr / seg)
            if not (join and cells[j] == last_cell):
                island = self.new_island()
            last_cell = cells[j]
            circ = math.tau * max(r0, r1)
            ring0, ring1, dirs = [], [], []
            for i in range(sides):
                a = math.tau * i / sides + phase
                d = (math.cos(a), 0.0, math.sin(a))
                dirs.append(d)
                ring0.append(self.bm.verts.new(B(vadd(c, (d[0] * r0, y0, d[2] * r0)))) if r0 > 1e-6 else None)
                ring1.append(self.bm.verts.new(B(vadd(c, (d[0] * r1, y1, d[2] * r1)))) if r1 > 1e-6 else None)
            if r0 <= 1e-6:
                ring0 = [self.bm.verts.new(B(vadd(c, (0.0, y0, 0.0))))] * sides
            if r1 <= 1e-6:
                ring1 = [self.bm.verts.new(B(vadd(c, (0.0, y1, 0.0))))] * sides
            smooth = abs(dy) > 1e-6 and abs(dr) < abs(dy) * 3.0
            for i in range(sides):
                k = (i + 1) % sides
                u0, u1 = circ * i / sides, circ * (i + 1) / sides
                md = vnorm(vadd(dirs[i], dirs[k]))
                nrm = (md[0] * n2[0], n2[1], md[2] * n2[0])
                va, vb = total - v_at, total - v_at - seg
                quad = [(ring0[i], (u0, va)), (ring0[k], (u1, va)), (ring1[k], (u1, vb)), (ring1[i], (u0, vb))]
                uniq, seen = [], set()
                for vert, uv in quad:
                    if id(vert) not in seen:
                        seen.add(id(vert))
                        uniq.append((vert, uv))
                if len(uniq) >= 3:
                    self._face([q[0] for q in uniq], [q[1] for q in uniq], cells[j], island, nrm, smooth)
            v_at += seg

    def mark(self):
        """Vertex count now: pass to xform_since() to move what you build next."""
        return len(self.bm.verts)

    def xform_since(self, mark, fn):
        """Move every vertex made since `mark` through fn(godot_point) -> godot_point
        (squash, tilt, lay a lathed shape on its side...)."""
        for v in list(self.bm.verts)[mark:]:
            v.co = B(fn(G(v.co)))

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



# =========================================================================== finishing

def atlas_uvs(p):
    kit = p.kit
    """Map every island's metre UVs into its atlas cell."""
    bm = p.bm
    islands = {}
    for f in bm.faces:
        islands.setdefault(f[p.isl_l], []).append(f)
    rng = random.Random(p.name)
    for isl, faces in sorted(islands.items()):
        key = faces[0][p.cell_l]
        cp, gp, up = kit.cell_px, kit.gutter, kit.use_px
        if key >= 100:
            cx, cy, _, _, _, _ = kit.cells[kit.names[(key - 100) // 4]]
            sub = (key - 100) % 4
            rect = (cx * cp + gp + (sub % 2) * up / 2, cy * cp + gp + (sub // 2) * up / 2, up / 2)
            mode, size = "fill", (1.0, 1.0)
        else:
            name = kit.names[key]
            cx, cy, size, mode, _, _ = kit.cells[name]
            rect = (cx * cp + gp, cy * cp + gp, up)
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


def to_object(kit, p, mats):
    atlas_uvs(p)
    for f in p.bm.faces:
        f.material_index = 1 if kit.is_metal(f[p.cell_l]) else 0
    me = bpy.data.meshes.new(p.name)
    p.bm.to_mesh(me)
    p.bm.free()
    me.materials.append(mats[0])
    me.materials.append(mats[1])
    obj = bpy.data.objects.new(p.name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def bake_ao(objs, distance=0.45):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 48
    sc.render.bake.target = "VERTEX_COLORS"
    world = sc.world or bpy.data.worlds.new("w")
    sc.world = world
    world.light_settings.distance = distance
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


