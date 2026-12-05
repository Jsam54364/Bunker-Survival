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
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bunker_materials as M  # noqa: E402
import kitlib  # noqa: E402
from kitlib import H, T, P as _P, vadd, vsub, vmul, vlen, vnorm, vcross  # noqa: E402,F401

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

KIT = kitlib.Kit("bunker", CELLS, drawn={"decals": M.decals})


def P(name, kind="prop"):
    return _P(KIT, name, kind)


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
    # Underside, a plain slope below the steps' inner corners.
    za, zb = z_start - run, -2.0
    p.quad((-w, H - 0.2, zb), (w, H - 0.2, zb), (w, 0.0, za), (-w, 0.0, za), "concrete", (0, -0.6, -0.8))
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


# Wall pipes: a main line (r 7 cm) and a smaller one further out and higher. Runs are
# built from straight 2 m pieces with an end piece at each end where the pipes bend back
# into the wall; a lone segment is "pipe_run", which bends into the wall at both ends.
PIPES = ((2.6, T + 0.13, 0.07, 8, 0.75), (2.8, T + 0.3, 0.045, 6, 0.88))   # y, z, r, sides, elbow x


def _pipes(p, left_end, right_end):
    for y, z, r, sides, ex in PIPES:
        pts = [(-1.0, y, z), (1.0, y, z)]
        if left_end:
            pts = [(-ex, y, T - 0.03), (-ex, y, z), (1.0, y, z)]
        if right_end:
            pts = pts[:-1] + [(ex, y, z), (ex, y, T - 0.03)]
        p.pipe(pts, r, sides, "steel", bend=r * 2.2)
        for end, on in ((-ex, left_end), (ex, right_end)):
            if on:   # flange where it meets the wall
                p.box((end, y, T + 0.012), (r * 2.9, r * 2.9, 0.024), "olive", skip=("back",))
    p.box((0, 2.66, T + 0.17), (0.06, 0.03, 0.34), "olive")
    p.box((0, 2.48, T + 0.13), (0.05, 0.05, 0.03), "olive")


def piece_pipe_run():
    p = P("pipe_run", "wall_item")
    _pipes(p, True, True)
    return p


def piece_pipe_straight():
    p = P("pipe_straight", "wall_item")
    _pipes(p, False, False)
    return p


def piece_pipe_end_l():
    p = P("pipe_end_l", "wall_item")
    _pipes(p, True, False)
    return p


def piece_pipe_end_r():
    p = P("pipe_end_r", "wall_item")
    _pipes(p, False, True)
    return p


def piece_pipe_drop():
    """A pipe coming out of the wall near the ceiling, down through a valve to a floor
    flange."""
    p = P("pipe_drop", "wall_item")
    z = T + 0.13
    p.pipe([(0, 2.75, T - 0.03), (0, 2.75, z), (0, 1.32, z)], 0.05, 8, "steel", bend=0.12)
    p.box((0, 2.75, T + 0.012), (0.15, 0.15, 0.024), "olive", skip=("back",))
    p.box((0, 1.22, z), (0.18, 0.2, 0.18), "olive")
    p.tube((0, 1.22, z + 0.09), (0, 1.22, z + 0.17), 0.022, 6, "steel")
    p.ring((0, 1.22, z + 0.18), (0, 0, 1), 0.12, 0.014, 10, "red", spokes=3)
    p.tube((0, 1.12, z), (0, 0.4, z), 0.04, 8, "steel")
    p.tube((0, 0.4, z), (0, 0.02, z), 0.06, 8, "steel")
    p.tube((0, 0.0, z), (0, 0.03, z), 0.1, 10, "olive", caps=True)
    for y in (2.1, 0.75):   # wall clamps
        p.box((0, y, (T + z) / 2), (0.05, 0.04, z - T), "olive", skip=("back",))
        p.tube((-0.06, y, z), (0.06, y, z), 0.055 if y > 1 else 0.065, 8, "olive")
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
    """Wall lamp: plate, arm, a conical shade (narrow end up, open below, painted on both
    sides) and a wire cage under the bulb."""
    p = P("lamp_wall", "lamp")
    y = 2.25
    c = T + 0.22
    p.box((0, y + 0.1, T + 0.02), (0.12, 0.2, 0.04), "olive")
    p.pipe([(0, y + 0.15, T + 0.035), (0, y + 0.15, c - 0.05), (0, y + 0.13, c)], 0.014, 6, "olive", bend=0.04)
    p.tube((0, y + 0.16, c), (0, y + 0.13, c), 0.04, 10, "olive", caps=True)
    p.tube((0, y + 0.13, c), (0, y + 0.02, c), 0.04, 10, "olive", r2=0.14, double=True)
    p.tube((0, y + 0.03, c), (0, y + 0.015, c), 0.142, 10, "olive", double=True)   # rolled rim
    rim = []
    for i in range(4):
        a = math.tau * i / 4 + math.pi / 4
        rim.append((math.cos(a) * 0.13, y + 0.02, c + math.sin(a) * 0.13))
    for q in rim:
        p.tube(q, (0, y - 0.12, c), 0.006, 4, "olive")
    p.tube((0, y - 0.125, c), (0, y - 0.11, c), 0.02, 6, "olive", caps=True)
    p.anchors["bulb"] = (0, y - 0.02, c)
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
           (-0.12, y - 0.04, T + 0.163), "decals:2", (0, 0, 1))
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


def piece_shelf_empty():
    """The stash shelving: the same steel unit with nothing on it (what you bring home is
    laid out on it). Origin floor centre; back at z = -0.225; shelves at SHELF_LEVELS."""
    p = P("shelf_empty")
    w, d, h = 1.0, 0.45, 1.9
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (w / 2 - 0.02), h / 2, sz * (d / 2 - 0.02)), (0.04, h, 0.04), "olive", skip=("bottom",))
    for y in SHELF_LEVELS:
        p.box((0, y, 0), (w - 0.012, 0.03, d - 0.012), "olive", skip=())
    p.box((0, h - 0.05, -d / 2 + 0.02), (w - 0.04, 0.05, 0.02), "olive")
    for y in SHELF_LEVELS:
        p.solid((0, y, 0), (w, 0.03, d))
    for sx in (-1, 1):
        p.solid((sx * (w / 2 - 0.02), h / 2, 0), (0.04, h, d))
    return p


SHELF_LEVELS = (0.12, 0.6, 1.08, 1.56)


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
    # Ladder on the +x side: two rails from the floor, clamped to both side rails.
    lx = w / 2 + 0.035
    for z in (0.2, 0.62):
        p.tube((lx, 0.0, z), (lx, 1.52, z), 0.015, 6, "olive", caps=True)
        for y in (0.3, 1.2):
            p.box((w / 2 + 0.012, y, z), (0.05, 0.04, 0.035), "olive")
    for y in (0.55, 0.8, 1.05, 1.42):
        p.tube((lx, y, 0.2), (lx, y, 0.62), 0.012, 5, "olive")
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


def piece_crate_open():
    """Open-top storage crate (plank sides, corner posts): things put in it stay in it.
    0.8 x 0.55 m, 0.42 high. Origin floor centre."""
    p = P("crate_open")
    w, d, h, t = 0.8, 0.55, 0.42, 0.025
    p.box((0, 0.03, 0), (w, 0.03, d), "wood", skip=("bottom",))
    for sz in (-1, 1):
        p.box((0, h / 2, sz * (d / 2 - t / 2)), (w, h, t), "wood", skip=("bottom",))
    for sx in (-1, 1):
        p.box((sx * (w / 2 - t / 2), h / 2, 0), (t, h, d - 2 * t), "wood", skip=("bottom",))
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (w / 2 - 0.02), h / 2, sz * (d / 2 - 0.02)), (0.05, h + 0.01, 0.05), "olive", skip=("bottom",))
    for sz in (-1, 1):
        p.box((0, h * 0.62, sz * (d / 2 + 0.004)), (w * 0.3, 0.05, 0.012), "olive")
    p.solid((0, 0.03, 0), (w, 0.04, d))
    for sz in (-1, 1):
        p.solid((0, h / 2, sz * (d / 2 - t / 2)), (w, h, t))
    for sx in (-1, 1):
        p.solid((sx * (w / 2 - t / 2), h / 2, 0), (t, h, d))
    p.anchors["inside"] = (0, 0.05, 0)
    return p


def piece_fuel_barrel():
    """Fuel storage drum standing on its end, a hand pump on top and a yellow tap low on
    the front (+z) over a drip tray. Origin floor centre."""
    p = P("fuel_barrel")
    r, h = 0.29, 0.88
    p.tube((0, 0.05, 0), (0, h + 0.05, 0), r, 12, "red", caps=True)
    for y in (0.35, 0.65):
        p.tube((0, y - 0.015, 0), (0, y + 0.015, 0), r + 0.012, 12, "red")
    for a in range(4):   # a low stand
        ang = math.tau * a / 4 + math.pi / 4
        p.box((math.cos(ang) * 0.2, 0.025, math.sin(ang) * 0.2), (0.06, 0.05, 0.06), "steel", skip=("bottom",))
    top = h + 0.05
    p.tube((-0.1, top, -0.05), (-0.1, top + 0.32, -0.05), 0.018, 6, "steel", caps=True)
    p.tube((-0.1, top + 0.3, -0.05), (0.06, top + 0.34, -0.05), 0.012, 5, "steel", caps=True)
    p.tube((-0.1, top + 0.22, -0.05), (-0.1, top + 0.22, 0.12), 0.012, 5, "steel", caps=True)
    p.tube((0.13, top, 0.1), (0.13, top + 0.02, 0.1), 0.035, 8, "steel", caps=True)
    p.tube((0, 0.2, r - 0.02), (0, 0.2, r + 0.07), 0.022, 8, "steel", caps=True)
    p.box((0, 0.24, r + 0.07), (0.07, 0.03, 0.03), "yellow")
    p.anchors["tap"] = (0, 0.2, r + 0.08)
    p.box((0, 0.012, r + 0.14), (0.26, 0.024, 0.2), "steel", skip=("bottom",))
    p.solid((0, (h + 0.05) / 2, 0), (2 * r, h + 0.05, 2 * r))
    return p


def piece_locker_open():
    """Steel locker with its door off (the door is separate: locker_door): back, sides,
    top, two shelves inside. 0.5 wide, 0.5 deep, 1.9 high; the opening faces +z."""
    p = P("locker_open")
    w, h, d, t = 0.5, 1.9, 0.5, 0.012
    p.box((0, h / 2, -d / 2 + t / 2), (w, h, t), "olive")
    for sx in (-1, 1):
        p.box((sx * (w / 2 - t / 2), h / 2, 0), (t, h, d), "olive")
    p.box((0, h - t / 2, 0), (w, t, d), "olive")
    p.box((0, 0.06, 0), (w, 0.12, d), "olive", skip=("bottom",))
    for y in LOCKER_SHELVES:
        p.box((0, y, -0.02), (w - 2 * t, 0.012, d - 0.06), "steel")
    p.box((0, 1.55, -d / 2 + 0.03), (0.3, 0.012, 0.012), "steel")
    p.solid((0, h / 2, -d / 2 + t / 2), (w, h, t * 2))
    for sx in (-1, 1):
        p.solid((sx * (w / 2 - t / 2), h / 2, 0), (t * 2, h, d))
    p.solid((0, h - t / 2, 0), (w, t * 2, d))
    p.solid((0, 0.06, 0), (w, 0.12, d))
    for y in LOCKER_SHELVES:
        p.solid((0, y, -0.02), (w, 0.02, d - 0.06))
    p.anchors["hinge"] = (-w / 2, h / 2, d / 2)
    return p


LOCKER_SHELVES = (0.75, 1.32)


def piece_locker_door():
    """Locker door: hinged at its left edge (the origin), vents near the top and bottom,
    a small yellow pull on the right."""
    p = P("locker_door", "dynamic")
    w, h = 0.5, 1.88
    p.box((w / 2, 0, 0.006), (w, h, 0.012), "olive")
    for yy in (h / 2 - 0.18, -h / 2 + 0.22):
        for k in range(3):
            p.box((w / 2 + 0.07, yy + k * 0.035, 0.013), (0.12, 0.012, 0.004), "rubber", skip=("back",))
    p.box((w - 0.05, 0.05, 0.02), (0.025, 0.12, 0.025), "yellow")
    return p


def piece_rack():
    """Heavy storage rack for the hangar: 2.0 wide, 0.6 deep, 2.4 high, four decks.
    Origin floor centre; back at z = -0.3."""
    p = P("rack")
    w, d, h = 2.0, 0.6, 2.4
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (w / 2 - 0.03), h / 2, sz * (d / 2 - 0.03)), (0.06, h, 0.06), "red", skip=("bottom",))
        for y in (0.6, 1.4, 2.1):
            p.tube((sx * (w / 2 - 0.03), y - 0.25, -d / 2 + 0.03), (sx * (w / 2 - 0.03), y + 0.25, d / 2 - 0.03), 0.012, 4, "red")
    for y in RACK_DECKS:
        p.box((0, y, 0), (w - 0.02, 0.04, d - 0.02), "olive", skip=())
        for sz in (-1, 1):
            p.box((0, y - 0.04, sz * (d / 2 - 0.03)), (w - 0.1, 0.08, 0.05), "red", skip=("back",))
    for y in RACK_DECKS:
        p.solid((0, y, 0), (w, 0.04, d))
    for sx in (-1, 1):
        p.solid((sx * (w / 2 - 0.03), h / 2, 0), (0.06, h, d))
    return p


RACK_DECKS = (0.15, 0.8, 1.45, 2.1)


def piece_pallet():
    """Wooden pallet 1.2 x 0.8 m, 0.14 high. Origin floor centre."""
    p = P("pallet")
    w, d = 1.2, 0.8
    for x in (-0.55, 0.0, 0.55):
        p.box((x, 0.05, 0), (0.1, 0.1, d), "wood", skip=("bottom",))
    for k in range(7):
        z = -d / 2 + 0.06 + k * (d - 0.12) / 6
        p.box((0, 0.12, z), (w, 0.025, 0.1), "wood")
    p.solid((0, 0.07, 0), (w, 0.14, d))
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
    # radiator core behind a fan guard (the fan itself is a moving part: gen_fan)
    p.quad((-0.932, 0.86, -0.36), (-0.932, 0.86, 0.36), (-0.932, 0.18, 0.36), (-0.932, 0.18, -0.36), "rubber", (-1, 0, 0))
    p.ring((-0.99, 0.52, 0), (-1, 0, 0), 0.3, 0.012, 14, "steel", spokes=4)
    p.anchors["fan"] = (-0.96, 0.52, 0.0)
    p.tube((0.3, 0.48, 0), (0.88, 0.48, 0), 0.3, 10, "machine", caps=True)
    p.tube((0.22, 0.48, 0), (0.3, 0.48, 0), 0.36, 10, "steel", caps=True)
    for k in range(6):
        x = 0.38 + k * 0.08
        p.tube((x, 0.48, 0), (x + 0.02, 0.48, 0), 0.31, 10, "steel")
    p.box((0.55, 1.0, -0.2), (0.42, 0.34, 0.24), "machine", skip=("bottom",))
    # day tank on the alternator, filler neck (the cap is a moving part: gen_cap)
    p.box((0.55, 0.92, 0.17), (0.5, 0.22, 0.34), "red", skip=("bottom",))
    for x in (0.38, 0.72):
        p.box((x, 0.85, 0.17), (0.04, 0.16, 0.36), "steel", skip=("bottom",))
    p.tube((0.7, 1.03, 0.24), (0.7, 1.075, 0.24), 0.032, 10, "steel", caps=True)
    p.anchors["cap"] = (0.7, 1.075, 0.24)
    # recoil starter on the engine's front, its cord coming out low (handle: gen_handle)
    m = p.mark()
    p.lathe([(0, 0), (0.13, 0), (0.14, 0.02), (0.14, 0.05), (0.12, 0.065), (0, 0.07)], 14, "machine")
    p.xform_since(m, lambda q: (q[0] - 0.45, -q[2] + 0.5, q[1] + 0.35))
    p.tube((-0.45, 0.4, 0.4), (-0.45, 0.4, 0.43), 0.016, 6, "steel", caps=True)
    p.anchors["pull"] = (-0.45, 0.4, 0.43)
    # stop switch on the control box's end, facing the door (lever: toggle_lever)
    p.anchors["stop"] = (0.762, 0.98, -0.2)
    p.quad((0.4, 1.12, -0.079), (0.52, 1.12, -0.079), (0.52, 1.0, -0.079), (0.4, 1.0, -0.079), "decals:0", (0, 0, 1))
    p.quad((0.58, 1.12, -0.079), (0.7, 1.12, -0.079), (0.7, 1.0, -0.079), (0.58, 1.0, -0.079), "decals:0", (0, 0, 1))
    p.quad((-0.12, 0.72, 0.352), (0.12, 0.72, 0.352), (0.12, 0.48, 0.352), (-0.12, 0.48, 0.352), "decals:1", (0, 0, 1))
    p.pipe([(-0.1, 0.9, -0.2), (-0.1, 1.35, -0.2), (-0.1, 1.6, -0.35), (-0.1, 3.0, -0.35)], 0.06, 8, "steel",
           bend=0.14, flanges=True)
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
    p.box((0, y, 0), (w, 0.06, d), "wood")
    p.box((0, 0.25, 0), (w - 0.1, 0.03, d - 0.1), "wood")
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
    p.box((0, y, 0), (w, 0.05, d), "wood")
    for sx in (-1, 1):
        p.box((sx * (w / 2 - 0.06), y - 0.05, 0), (0.03, 0.05, d - 0.12), "steel")
    for sz in (-1, 1):
        p.box((0, y - 0.05, sz * (d / 2 - 0.06)), (w - 0.12, 0.05, 0.03), "steel")
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (w / 2 - 0.06), y / 2, sz * (d / 2 - 0.06)), (0.04, y, 0.04), "steel", skip=("bottom", "top"))
    p.solid((0, y / 2, 0), (w, y + 0.03, d))
    return p


def piece_chair():
    p = P("chair")
    s, y = 0.42, 0.45
    p.box((0, y, 0), (s, 0.04, s), "wood")
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.box((sx * (s / 2 - 0.03), y / 2, sz * (s / 2 - 0.03)), (0.03, y, 0.03), "steel", skip=("bottom", "top"))
        p.box((sx * (s / 2 - 0.03), y + 0.02 + 0.21, -(s / 2 - 0.03)), (0.03, 0.42, 0.03), "steel", skip=("bottom",))
    p.box((0, y + 0.33, -(s / 2 - 0.03)), (s, 0.16, 0.025), "wood")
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
           (0.2, y, T + d + 0.004), "decals:3", (0, 0, 1))
    p.box((0.3, y - 0.2, T + d + 0.03), (0.22, 0.12, 0.06), "yellow")
    p.box((0, y + h / 2 + (H - y - h / 2) / 2, T + 0.16), (0.3, H - y - h / 2, 0.3), "steel", skip=("back", "top"))
    p.solid((0, y, T + d / 2), (w, h, d))
    return p


# --------------------------------------------------------------------------- flooded rooms

POOL = 0.6   # a flooded room's floor sits this far below its doorways


def piece_pool_wall():
    """Concrete lining below the walls of a sunken (flooded) room: 2 m wide, POOL high,
    face at z = +T like a wall. Origin at the sunken floor."""
    p = P("pool_wall", "wall")
    p.quad((-1, POOL, T), (1, POOL, T), (1, 0, T), (-1, 0, T), "concrete", (0, 0, 1))
    p.box((0, POOL - 0.02, T + 0.02), (2.0, 0.04, 0.04), "concrete", skip=("back", "left", "right"))
    p.solid((0, POOL / 2, 0), (2.0, POOL, 2 * T))
    return p


def piece_pool_steps():
    """Steps down from a doorway into a sunken room: a threshold under the door, two
    steps, a ramp for collision. Origin at the sunken floor on the wall line."""
    p = P("pool_steps", "fixture")
    w = 1.4
    rise = POOL / 3
    p.box((0, POOL / 2, T / 2), (w, POOL, T), "concrete", skip=("bottom", "back"))
    for k in range(2):
        top = POOL - (k + 1) * rise
        z0 = T + k * 0.3
        p.box((0, top / 2, z0 + 0.15), (w, top, 0.3), "concrete", skip=("bottom", "back"))
        p.box((0, top - 0.012, z0 + 0.3 - 0.02), (w - 0.01, 0.03, 0.045), "steel", skip=("bottom", "back"))
    p.solid((0, POOL / 2, T / 2 - 0.02), (w, POOL, T + 0.04))
    length = 0.95
    ang = math.degrees(math.atan2(POOL, length))
    nrm = (0, math.cos(math.radians(ang)), math.sin(math.radians(ang)))
    mid = (0, POOL / 2 - nrm[1] * 0.1, T + length / 2 - nrm[2] * 0.1)
    p.solid(mid, (w, 0.2, math.hypot(POOL, length)), (ang, 0, 0))
    return p


# --------------------------------------------------------------------------- collapsed variants

def piece_wall_cracked():
    """Collapsed variant of a wall: the face bulges and spalls, rebar pokes out."""
    p = P("wall_cracked", "wall")
    nu, nv = 6, 9
    rng = random.Random(3)

    def bulge(x, y):
        return 0.09 * math.exp(-((x - 0.35) ** 2 + (y - 2.0) ** 2) / 0.35)

    rows = []
    for j in range(nv + 1):
        y = H - H * j / nv
        row = []
        for i in range(nu + 1):
            x = -1 + 2 * i / nu
            edge = i in (0, nu) or j in (0, nv)
            z = T + (0.0 if edge else bulge(x, y) + rng.uniform(-0.008, 0.008))
            row.append((x, y, z))
        rows.append(row)
    wall_isl, spall_isl = p.new_island(), p.new_island()
    for j in range(nv):
        for i in range(nu):
            pts = [rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]]
            vs = [p.bm.verts.new(kitlib.B(q)) for q in pts]
            uvs = [(q[0] + 1, H - q[1]) for q in pts]
            spalled = max(q[2] for q in pts) - T > 0.045
            p._face(vs, uvs, "concrete" if spalled else "wall", spall_isl if spalled else wall_isl, (0, 0, 1))
    for k in range(4):
        a = (0.2 + k * 0.1, 1.75 + k * 0.15, T + 0.02)
        b = (a[0] + rng.uniform(-0.1, 0.15), a[1] + rng.uniform(-0.3, 0.1), T + 0.2 + rng.uniform(0, 0.12))
        p.tube(a, b, 0.008, 4, "steel")
    p.solid((0, H / 2, T / 2), (2, H, T))
    return p


def piece_ceiling_collapsed():
    """Collapsed variant of a ceiling: a 1 m hole into a dark cavity, rebar hanging."""
    p = P("ceiling_collapsed", "ceiling")
    isl = p.new_island()
    for j in range(4):
        for i in range(4):
            if i in (1, 2) and j in (1, 2):
                continue
            x0, z0 = -1 + i * 0.5, -1 + j * 0.5
            p.quad((x0, 0, z0), (x0 + 0.5, 0, z0), (x0 + 0.5, 0, z0 + 0.5), (x0, 0, z0 + 0.5), "ceiling", (0, -1, 0),
                   isl, (i * 0.5, j * 0.5))
    rim = p.new_island()
    d, top = 0.5, 0.55
    for (a, b, n) in (((-d, -d), (d, -d), (0, 0, 1)), ((d, -d), (d, d), (-1, 0, 0)),
                      ((d, d), (-d, d), (0, 0, -1)), ((-d, d), (-d, -d), (1, 0, 0))):
        p.quad((a[0], top, a[1]), (b[0], top, b[1]), (b[0], 0, b[1]), (a[0], 0, a[1]), "concrete", n, rim)
    p.quad((-d, top, -d), (d, top, -d), (d, top, d), (-d, top, d), "rubber", (0, -1, 0))
    rng = random.Random(8)
    for k in range(6):
        x = rng.uniform(-d, d)
        z = rng.choice((-d, d))
        if k % 2:
            x, z = z, x
        p.tube((x, 0.02, z), (x * 0.7, -rng.uniform(0.25, 0.6), z * 0.7), 0.008, 4, "steel")
    return p


# --------------------------------------------------------------------------- derelict fittings

def piece_breaker_box():
    """Power junction for a section: the yellow lever restores power (lever is separate)."""
    p = P("breaker_box", "wall_item")
    y = 1.45
    p.box((0, y, T + 0.09), (0.42, 0.6, 0.18), "olive", skip=("back",))
    p.box((0, y + 0.33, T + 0.09), (0.46, 0.06, 0.2), "hazard", skip=("back",))
    p.quad((-0.1, y + 0.22, T + 0.181), (0.1, y + 0.22, T + 0.181), (0.1, y + 0.02, T + 0.181),
           (-0.1, y + 0.02, T + 0.181), "decals:2", (0, 0, 1))
    p.box((0.13, y - 0.12, T + 0.2), (0.08, 0.22, 0.04), "steel", skip=("back",))
    p.tube((0, y + 0.36, T + 0.04), (0, H, T + 0.04), 0.03, 6, "steel")
    p.solid((0, y, T + 0.09), (0.42, 0.6, 0.18))
    p.anchors["lever"] = (0.13, y - 0.04, T + 0.23)
    return p


def piece_breaker_lever():
    """Big T-handle on a pivot; origin at the pivot, handle up = off."""
    p = P("breaker_lever", "dynamic")
    p.box((0, 0.11, 0.02), (0.03, 0.22, 0.03), "steel")
    p.tube((-0.07, 0.22, 0.02), (0.07, 0.22, 0.02), 0.02, 6, "yellow", caps=True)
    return p


def piece_card_reader():
    """Keycard reader beside a locked door; the coloured lamp is added in Godot."""
    p = P("card_reader", "wall_item")
    y = 1.3
    p.box((0, y, T + 0.025), (0.1, 0.17, 0.05), "steel", skip=("back",))
    p.box((0, y - 0.02, T + 0.051), (0.07, 0.008, 0.004), "rubber", skip=("back",))
    p.tube((0, y + 0.085, T + 0.02), (0, H, T + 0.02), 0.012, 5, "steel")
    p.anchors["lamp"] = (0, y + 0.05, T + 0.052)
    return p


PIECES = [
    piece_floor, piece_ceiling, piece_wall, piece_doorway, piece_blast_frame, piece_blast_leaf,
    piece_blast_wheel, piece_stairs, piece_pillar, piece_pipe_run, piece_pipe_straight, piece_pipe_end_l,
    piece_pipe_end_r, piece_pipe_drop, piece_vent, piece_pool_wall, piece_pool_steps,
    piece_cable_tray, piece_lamp_ceiling, piece_lamp_wall, piece_switch_plate, piece_switch_lever,
    piece_fuse_box, piece_shelf, piece_shelf_empty, piece_bunk, piece_locker, piece_crate,
    lambda: piece_crate("crate_small", 0.5), piece_drum, piece_generator, piece_workbench,
    piece_crate_open, piece_fuel_barrel, piece_locker_open, piece_locker_door, piece_rack, piece_pallet,
    piece_table, piece_chair, piece_water_tank, piece_air_filter,
    piece_wall_cracked, piece_ceiling_collapsed, piece_breaker_box, piece_breaker_lever,
    piece_card_reader,
]



if __name__ == "__main__":
    a = sys.argv[1:]
    if "--" in a:
        a = a[a.index("--") + 1:]
    KIT.main(a, PIECES)
