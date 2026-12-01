"""Stage 1 textures: test-room surfaces, the metal matcap.

Each texture is a procedural Blender material baked to a small PNG and palette-reduced
(see pslib.py). Re-run any time; output is deterministic.

    python3 tools/blender/stage1_textures.py            # all
    python3 tools/blender/stage1_textures.py floor_concrete matcap_steel
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pslib  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402


# --------------------------------------------------------------------------- surfaces

def floor_concrete(nb):
    """2 x 2 m poured slab: tone variation, aggregate, stains, hairline cracks, joints."""
    vec, w = nb.torus(2.0, 2.0)
    broad, _ = nb.noise(vec, w, 1.1, detail=6.0, rough=0.6)
    col = nb.ramp(broad, [(0.32, "#59554d"), (0.5, "#6a665c"), (0.68, "#78736a")])

    v2, w2 = nb.offset(vec, w, 3.0)
    grain, _ = nb.noise(v2, w2, 22.0, detail=3.0, rough=0.7)
    col = nb.mix(nb.remap(grain, 0.38, 0.7, 0.0, 0.32), col, "#46423c")

    d, cell = nb.voronoi(vec, w, 38.0)
    speck = nb.sub(1.0, nb.smooth(0.07, 0.16, d))
    light = nb.math("GREATER_THAN", cell, 0.55)
    col = nb.mix(nb.mul(nb.mul(speck, light), 0.45), col, "#8d887d")
    col = nb.mix(nb.mul(nb.mul(speck, nb.sub(1.0, light)), 0.35), col, "#3f3b35")

    v3, w3 = nb.offset(vec, w, 7.0)
    v3, w3 = nb.warp(v3, w3, 0.25, 1.5)
    stain, _ = nb.noise(v3, w3, 0.55, detail=3.0)
    col = nb.mix(nb.remap(stain, 0.5, 0.72, 0.0, 0.55), col, "#3a342b")

    v4, w4 = nb.warp(*nb.offset(vec, w, 11.0), 0.12, 2.0)
    edge, _ = nb.voronoi(v4, w4, 1.0, feature="DISTANCE_TO_EDGE")
    crack = nb.sub(1.0, nb.smooth(0.003, 0.011, edge))
    mask, _ = nb.noise(*nb.offset(vec, w, 13.0), 0.9, detail=2.0)
    col = nb.mix(nb.mul(crack, nb.smooth(0.48, 0.6, mask)), col, "#2b2824")

    joint = nb.math("MAXIMUM", nb.edge_line(nb.u, 0.012), nb.edge_line(nb.v, 0.012))
    col = nb.mix(nb.mul(joint, 0.85), col, "#302d29")
    return col


def concrete_base(nb, vec, w, lo="#6a665e", mid="#77736a", hi="#837e74"):
    broad, _ = nb.noise(vec, w, 1.3, detail=6.0, rough=0.6)
    col = nb.ramp(broad, [(0.32, lo), (0.5, mid), (0.68, hi)])
    grain, _ = nb.noise(*nb.offset(vec, w, 2.0), 26.0, detail=3.0, rough=0.7)
    return nb.mix(nb.remap(grain, 0.4, 0.7, 0.0, 0.25), col, "#4d4943")


def wall_paint(nb):
    """2 m wide x 3 m tall (tiles sideways): green dado, off-white upper, chips, streaks."""
    vec, w = nb.torus(2.0, None, span_v=3.0)
    concrete = concrete_base(nb, vec, w)

    tone, _ = nb.noise(*nb.offset(vec, w, 1.0), 1.6, detail=4.0)
    lower = nb.ramp(tone, [(0.35, "#465544"), (0.65, "#536250")])
    upper = nb.ramp(tone, [(0.35, "#96938a"), (0.65, "#a6a396")])
    band = nb.smooth(0.364, 0.368, nb.v)  # 1.1 m dado line
    paint = nb.mix(band, lower, upper)
    stripe = nb.sub(1.0, nb.smooth(0.006, 0.009, nb.math("ABSOLUTE", nb.sub(nb.v, 0.372))))
    paint = nb.mix(stripe, paint, "#27302a")

    chip_n, _ = nb.noise(*nb.offset(vec, w, 5.0), 3.2, detail=8.0, rough=0.62)
    chip_n = nb.add(chip_n, nb.mul(nb.sub(1.0, nb.v), 0.07))
    chip = nb.smooth(0.66, 0.68, chip_n)
    rim = nb.mul(nb.smooth(0.62, 0.66, chip_n), nb.sub(1.0, chip))
    paint = nb.mix(nb.mul(rim, 0.5), paint, "#2f2f2a")
    col = nb.mix(chip, paint, concrete)

    dirt, _ = nb.noise(*nb.offset(vec, w, 9.0), 0.8, detail=3.0)
    col = nb.mix(nb.remap(dirt, 0.45, 0.75, 0.0, 0.28), col, "#3a362e")

    sv, sw = nb.torus(2.0, None, stretch=(1.0, 0.1), span_v=3.0)
    streak, _ = nb.noise(*nb.offset(sv, sw, 4.0), 9.0, detail=3.0)
    smask, _ = nb.noise(*nb.offset(vec, w, 6.0), 1.2, detail=2.0)
    s_amt = nb.mul(nb.mul(nb.smooth(0.52, 0.68, streak), nb.smooth(0.45, 0.65, smask)),
                   nb.remap(nb.v, 0.25, 1.0, 0.1, 0.55))
    col = nb.mix(s_amt, col, "#55462f")

    floor_grime = nb.mul(nb.sub(1.0, nb.smooth(0.0, 0.07, nb.v)), 0.6)
    col = nb.mix(floor_grime, col, "#302b24")
    return col


def ceiling_concrete(nb):
    """2 x 2 m board-formed concrete: 8 boards along V, seams, grain, water rings."""
    vec, w = nb.torus(2.0, 2.0)
    col = concrete_base(nb, vec, w, "#66645e", "#72706a", "#7e7c75")
    board = nb.hash01(nb.cell(nb.u, 8), 0.0, 4.0)
    col = nb.mix(nb.remap(board, 0.0, 1.0, 0.0, 0.22), col, "#55534d")
    gv, gw = nb.torus(2.0, 2.0, stretch=(1.0, 0.08))
    grain, _ = nb.noise(*nb.offset(gv, gw, 3.0), 16.0, detail=4.0)
    col = nb.mix(nb.remap(grain, 0.45, 0.65, 0.0, 0.18), col, "#4a4843")
    seam = nb.stripes(nb.u, 8, 0.006)
    col = nb.mix(nb.mul(seam, 0.7), col, "#3a3834")

    wv, ww = nb.warp(*nb.offset(vec, w, 8.0), 0.2, 1.4)
    wet, _ = nb.noise(wv, ww, 0.6, detail=3.0)
    ring = nb.mul(nb.smooth(0.56, 0.585, wet), nb.sub(1.0, nb.smooth(0.585, 0.61, wet)))
    col = nb.mix(nb.remap(wet, 0.55, 0.75, 0.0, 0.3), col, "#4b4234")
    col = nb.mix(nb.mul(ring, 0.6), col, "#3d3427")
    return col


def painted_metal(nb, paint_lo, paint_hi, size=1.0, chips=0.7, rust=0.6, seed=0.0):
    vec, w = nb.torus(size, size)
    vec, w = nb.offset(vec, w, seed)
    mott, _ = nb.noise(vec, w, 3.0, detail=5.0)
    paint = nb.ramp(mott, [(0.35, paint_lo), (0.65, paint_hi)])

    scv, scw = nb.torus(size, size, stretch=(0.05, 1.0))
    scr, _ = nb.noise(*nb.offset(scv, scw, seed + 2.0), 28.0, detail=2.0)
    line = nb.sub(1.0, nb.smooth(0.004, 0.012, nb.math("ABSOLUTE", nb.sub(scr, 0.5))))
    smask, _ = nb.noise(*nb.offset(vec, w, 3.0), 2.0, detail=2.0)
    paint = nb.mix(nb.mul(line, nb.mul(nb.smooth(0.55, 0.7, smask), 0.45)), paint, "#666756")

    cn, _ = nb.noise(*nb.offset(vec, w, 5.0), 4.0, detail=8.0, rough=0.62)
    chip = nb.smooth(0.72 - chips * 0.06, 0.74 - chips * 0.06, cn)
    halo = nb.smooth(0.6 - rust * 0.06, 0.72 - chips * 0.06, cn)
    paint = nb.mix(nb.mul(nb.sub(halo, chip), rust * 0.6), paint, "#6b3d21")
    steel, _ = nb.noise(*nb.offset(vec, w, 7.0), 12.0, detail=3.0)
    bare = nb.ramp(steel, [(0.3, "#34332f"), (0.7, "#4a4842")])
    col = nb.mix(chip, paint, bare)
    grime, _ = nb.noise(*nb.offset(vec, w, 9.0), 1.2, detail=3.0)
    return nb.mix(nb.remap(grime, 0.45, 0.75, 0.0, 0.3), col, "#2c2a25")


def metal_olive(nb):
    return painted_metal(nb, "#434830", "#535839", seed=1.0)


def paint_yellow(nb):
    """The 'you can use this' paint: worn safety yellow."""
    return painted_metal(nb, "#b88f1c", "#cfa52b", chips=0.9, rust=0.4, seed=4.0)


def pipe_steel(nb):
    vec, w = nb.torus(1.0, 1.0)
    base, _ = nb.noise(vec, w, 2.5, detail=5.0)
    col = nb.ramp(base, [(0.3, "#575a58"), (0.7, "#6d706d")])
    mv, mw = nb.torus(1.0, 1.0, stretch=(0.04, 1.0))
    mill, _ = nb.noise(*nb.offset(mv, mw, 2.0), 22.0, detail=2.0)
    col = nb.mix(nb.remap(mill, 0.4, 0.6, 0.0, 0.25), col, "#4a4c4a")
    rn, _ = nb.noise(*nb.offset(vec, w, 4.0), 3.0, detail=7.0, rough=0.65)
    col = nb.mix(nb.smooth(0.56, 0.62, rn), col, "#6a3b1e")
    col = nb.mix(nb.smooth(0.63, 0.7, rn), col, "#8b5327")
    return col


def crate_wood(nb):
    """One crate face (0..1): four painted planks inside a frame, worn to bare wood."""
    vec, w = nb.torus(1.0, 1.0)
    plank = nb.hash01(nb.cell(nb.v, 4), 0.0, 2.0)
    gv, gw = nb.torus(1.0, 1.0, stretch=(0.08, 1.0))
    grain, _ = nb.noise(*nb.offset(gv, gw, 1.0), 26.0, detail=4.0)
    wood = nb.ramp(nb.add(nb.mul(grain, 0.7), nb.mul(plank, 0.3)), [(0.3, "#5e4329"), (0.7, "#86643f")])
    paint = nb.ramp(plank, [(0.0, "#555737"), (1.0, "#63653f")])
    paint = nb.mix(nb.remap(grain, 0.4, 0.7, 0.0, 0.2), paint, "#3f402a")

    fu = nb.math("MINIMUM", nb.u, nb.sub(1.0, nb.u))
    fv = nb.math("MINIMUM", nb.v, nb.sub(1.0, nb.v))
    frame = nb.sub(1.0, nb.smooth(0.085, 0.095, nb.math("MINIMUM", fu, fv)))
    paint = nb.mix(nb.mul(frame, 0.6), paint, "#4a4c30")
    gaps = nb.mul(nb.stripes(nb.v, 4, 0.012), nb.sub(1.0, frame))
    edge = nb.sub(1.0, nb.smooth(0.0, 0.02, nb.math("ABSOLUTE", nb.sub(nb.math("MINIMUM", fu, fv), 0.09))))

    wear_n, _ = nb.noise(*nb.offset(vec, w, 3.0), 5.0, detail=6.0)
    wear = nb.smooth(0.6, 0.64, nb.add(wear_n, nb.mul(nb.sub(1.0, nb.smooth(0.0, 0.05, nb.math("MINIMUM", fu, fv))), 0.25)))
    col = nb.mix(wear, paint, wood)
    col = nb.mix(nb.mul(gaps, 0.9), col, "#1f1a13")
    col = nb.mix(nb.mul(edge, 0.7), col, "#2a2418")
    return col


def door_blast(nb):
    """One 2 x 2.4 m steel door leaf: panels, rivet rows, hazard band, rust streaks."""
    vec, w = nb.torus(2.0, None, span_v=2.4)
    tone, _ = nb.noise(vec, w, 2.0, detail=5.0)
    col = nb.ramp(tone, [(0.3, "#4f524f"), (0.7, "#626561")])
    panel = nb.math("MAXIMUM", nb.stripes(nb.v, 3, 0.006), nb.edge_line(nb.u, 0.03))
    col = nb.mix(nb.mul(panel, 0.8), col, "#2a2b29")

    # rivets: one row just above/below each panel seam, 14 across
    ru = nb.mul(nb.sub(nb.math("FRACT", nb.mul(nb.u, 14.0)), 0.5), 2.0 / 14.0)
    rv = nb.mul(nb.sub(nb.math("FRACT", nb.add(nb.mul(nb.v, 3.0), 0.5)), 0.5), 2.4 / 3.0)
    rv = nb.sub(nb.math("ABSOLUTE", rv), 0.35)
    rd = nb.math("SQRT", nb.add(nb.mul(ru, ru), nb.mul(rv, rv)))
    rivet = nb.sub(1.0, nb.smooth(0.011, 0.016, rd))
    col = nb.mix(rivet, col, "#7a7c77")
    col = nb.mix(nb.mul(nb.sub(1.0, nb.smooth(0.016, 0.022, rd)), nb.sub(1.0, rivet)), col, "#2b2c2a")

    diag = nb.math("FRACT", nb.mul(nb.add(nb.mul(nb.u, 2.0), nb.mul(nb.v, 2.4)), 1.0 / 0.3))
    hz = nb.ramp(nb.smooth(0.49, 0.51, diag), [(0.0, "#c29a26"), (1.0, "#1c1b19")])
    band = nb.sub(1.0, nb.smooth(0.118, 0.122, nb.v))
    hn, _ = nb.noise(*nb.offset(vec, w, 4.0), 5.0, detail=7.0)
    hz = nb.mix(nb.smooth(0.62, 0.66, hn), hz, "#3d3c38")
    col = nb.mix(band, col, hz)

    sv, sw = nb.torus(2.0, None, stretch=(1.0, 0.08), span_v=2.4)
    streak, _ = nb.noise(*nb.offset(sv, sw, 6.0), 10.0, detail=3.0)
    smask, _ = nb.noise(*nb.offset(vec, w, 8.0), 1.4, detail=2.0)
    col = nb.mix(nb.mul(nb.mul(nb.smooth(0.55, 0.7, streak), nb.smooth(0.42, 0.62, smask)), 0.7), col, "#6a3c1f")
    grime = nb.mul(nb.sub(1.0, nb.smooth(0.0, 0.2, nb.v)), 0.35)
    return nb.mix(grime, col, "#2a261f")


SURFACES = {
    "floor_concrete": (floor_concrete, 256),
    "wall_paint": (wall_paint, 256),
    "ceiling_concrete": (ceiling_concrete, 256),
    "metal_olive": (metal_olive, 256),
    "paint_yellow": (paint_yellow, 128),
    "pipe_steel": (pipe_steel, 128),
    "crate_wood": (crate_wood, 128),
    "door_blast": (door_blast, 256),
}


# --------------------------------------------------------------------------- matcap

def matcap_steel():
    """Sphere-map for metal: a dull steel ball lit by an overhead strip and a cold side light.

    The game samples it with view-space reflection, so 'up' here is up on screen.
    """
    sc = pslib.reset_scene(samples=400)
    size = 128
    sc.render.resolution_x = size
    sc.render.resolution_y = size
    sc.render.film_transparent = False
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGB"
    world = bpy.data.worlds.new("w")
    sc.world = world
    if not world.node_tree:
        world.use_nodes = True
    bg = world.node_tree.nodes.get("Background") or world.node_tree.nodes.new("ShaderNodeBackground")
    bg.inputs["Color"].default_value = pslib.lin("#1c1e20")
    out = next(n for n in world.node_tree.nodes if n.type == "OUTPUT_WORLD")
    world.node_tree.links.new(bg.outputs[0], out.inputs["Surface"])

    bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=48, radius=1.0)
    ball = bpy.context.active_object
    bpy.ops.object.shade_smooth()
    m = bpy.data.materials.new("steel")
    if not m.node_tree:
        m.use_nodes = True
    p = m.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value = pslib.lin("#a9aaa6")
    p.inputs["Metallic"].default_value = 1.0
    p.inputs["Roughness"].default_value = 0.34
    ball.data.materials.append(m)

    def panel(name, loc, scale, colour, strength):
        bpy.ops.mesh.primitive_plane_add(size=1.0, location=loc)
        o = bpy.context.active_object
        o.scale = scale
        d = -o.location.normalized()
        o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
        em = bpy.data.materials.new(name)
        if not em.node_tree:
            em.use_nodes = True
        nt = em.node_tree
        nt.nodes.clear()
        e = nt.nodes.new("ShaderNodeEmission")
        e.inputs["Color"].default_value = pslib.lin(colour)
        e.inputs["Strength"].default_value = strength
        o_ = nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(e.outputs[0], o_.inputs["Surface"])
        o.data.materials.append(em)

    # Blender: camera on -Y looking +Y, Z up.
    panel("strip", (0.0, -1.2, 3.2), (3.2, 0.7, 1.0), "#fff1d8", 7.0)
    panel("side", (-3.0, -1.6, 0.6), (1.2, 2.2, 1.0), "#cfd8e0", 1.4)
    panel("rim", (2.6, 0.8, 1.4), (0.6, 1.6, 1.0), "#ffe2b8", 1.6)
    panel("floor", (0.0, -1.0, -3.0), (5.0, 5.0, 1.0), "#5a4d3e", 0.6)

    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 2.0
    cam = bpy.data.objects.new("cam", cam_data)
    sc.collection.objects.link(cam)
    cam.location = (0.0, -6.0, 0.0)
    cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    sc.camera = cam

    tmp = "/tmp/matcap_render.png"
    sc.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    rgb = np.asarray(Image.open(tmp).convert("RGB"), dtype=np.float32) / 255.0
    return pslib.finish("matcap_steel", rgb, colors=128, dither=1.5)


def contact_sheet(names, path="/tmp/stage1_textures.png"):
    tiles = [Image.open(os.path.join(pslib.TEX_DIR, n + ".png")).convert("RGB").resize((256, 256)) for n in names]
    sheet = Image.new("RGB", (256 * 4 + 12, 256 * ((len(tiles) + 3) // 4) + 4 * ((len(tiles) + 3) // 4)), "#202020")
    for i, t in enumerate(tiles):
        sheet.paste(t, ((i % 4) * 260, (i // 4) * 260))
    sheet.save(path)
    return path


def main(argv):
    want = argv or list(SURFACES) + ["matcap_steel"]
    for name in want:
        if name == "matcap_steel":
            print("matcap ->", matcap_steel())
            continue
        fn, size = SURFACES[name]
        print(name, "->", pslib.bake_texture(name, fn, size=size))
    print("sheet:", contact_sheet(want))


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--" in args:
        args = args[args.index("--") + 1:]
    main(args)
