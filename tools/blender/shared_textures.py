"""Textures shared by every kit: the sphere-map matcap used for metal shine.

Rendered with Cycles and palette-reduced (see pslib.py). Re-run any time; output is
deterministic.

    python3 tools/blender/shared_textures.py
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pslib  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402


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
    rgb = pslib.pixelate(rgb, 2)   # chunky reflections to match the textures
    return pslib.finish("matcap_steel", rgb, colors=32, dither=4.0)


def main(argv):
    print("matcap ->", matcap_steel())


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--" in args:
        args = args[args.index("--") + 1:]
    main(args)
