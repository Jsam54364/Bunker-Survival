"""Shared helpers for the headless Blender asset scripts.

Every texture in the game is a procedural Blender material baked to a small image, then
reduced to a PS2-style palette (about 256 colours, light ordered dithering). Scripts in this
folder import this module:

    import os, sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import pslib

Needs the `bpy` module plus Pillow and numpy:
    pip install bpy==5.3.0 pillow numpy

Tiling: noise and Voronoi are sampled on a flat 4D torus built from the UVs (see NB.torus),
so a texture repeats with no seam. Coordinates on the torus are in metres, so a node's
Scale is "features per metre" no matter how big the texture is.
"""
import math
import os

import bpy
import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TEX_DIR = os.path.join(ROOT, "assets", "textures")
TAU = math.tau


# --------------------------------------------------------------------------- colour

def lin(c):
    """'#rrggbb' (sRGB, as you'd pick it) -> linear RGBA tuple for Blender node defaults."""
    if isinstance(c, str):
        c = c.lstrip("#")
        c = tuple(int(c[i:i + 2], 16) / 255.0 for i in (0, 2, 4))

    def f(v):
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4

    return (f(c[0]), f(c[1]), f(c[2]), 1.0)


# --------------------------------------------------------------------------- scene

def reset_scene(samples=6):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = False
    sc.render.bake.margin = 0
    sc.view_settings.view_transform = "Standard"
    return sc


# --------------------------------------------------------------------------- node builder

class NB:
    """Small wrapper that builds a shader node tree from code.

    Methods return output sockets, and any input may be a socket or a plain value.
    """

    def __init__(self, mat):
        self.nt = mat.node_tree
        self.nt.nodes.clear()
        self.out = self.nt.nodes.new("ShaderNodeOutputMaterial")
        tc = self.nt.nodes.new("ShaderNodeTexCoord")
        sep = self.nt.nodes.new("ShaderNodeSeparateXYZ")
        self.nt.links.new(tc.outputs["UV"], sep.inputs[0])
        self.u = sep.outputs["X"]
        self.v = sep.outputs["Y"]  # 0 at the bottom of the image, 1 at the top

    # -- plumbing
    @staticmethod
    def _sock(socks, name, typ=None):
        for s in socks:
            if s.name == name and s.enabled and (typ is None or s.type == typ):
                return s
        raise KeyError(name)

    def _set(self, sock, value):
        if isinstance(value, bpy.types.NodeSocket):
            self.nt.links.new(value, sock)
        else:
            sock.default_value = value

    def new(self, kind, **props):
        n = self.nt.nodes.new(kind)
        for k, v in props.items():
            setattr(n, k, v)
        return n

    # -- maths
    def math(self, op, a, b=0.0, c=0.0, clamp=False):
        n = self.new("ShaderNodeMath", operation=op, use_clamp=clamp)
        self._set(n.inputs[0], a)
        self._set(n.inputs[1], b)
        self._set(n.inputs[2], c)
        return n.outputs[0]

    def add(self, a, b, clamp=False):
        return self.math("ADD", a, b, clamp=clamp)

    def sub(self, a, b, clamp=False):
        return self.math("SUBTRACT", a, b, clamp=clamp)

    def mul(self, a, b, clamp=False):
        return self.math("MULTIPLY", a, b, clamp=clamp)

    def smooth(self, lo, hi, x):
        """smoothstep(lo, hi, x)"""
        n = self.new("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP")
        self._set(n.inputs["Value"], x)
        n.inputs["From Min"].default_value = lo
        n.inputs["From Max"].default_value = hi
        n.inputs["To Min"].default_value = 0.0
        n.inputs["To Max"].default_value = 1.0
        return n.outputs["Result"]

    def remap(self, x, lo, hi, to_lo=0.0, to_hi=1.0):
        n = self.new("ShaderNodeMapRange", clamp=True)
        self._set(n.inputs["Value"], x)
        n.inputs["From Min"].default_value = lo
        n.inputs["From Max"].default_value = hi
        n.inputs["To Min"].default_value = to_lo
        n.inputs["To Max"].default_value = to_hi
        return n.outputs["Result"]

    def xyz(self, x, y, z):
        n = self.new("ShaderNodeCombineXYZ")
        self._set(n.inputs[0], x)
        self._set(n.inputs[1], y)
        self._set(n.inputs[2], z)
        return n.outputs[0]

    def edge_line(self, coord, width):
        """1 on a thin line where `coord` (0..1) wraps around, 0 elsewhere."""
        e = self.math("MINIMUM", coord, self.sub(1.0, coord))
        return self.sub(1.0, self.smooth(width * 0.5, width, e))

    def stripes(self, coord, count, width):
        """1 on `count` evenly spaced thin lines across `coord` (tiles cleanly)."""
        f = self.math("FRACT", self.mul(coord, float(count)))
        return self.edge_line(f, width * count)

    def cell(self, coord, count):
        """Integer index of the band `coord` falls in, for per-board/per-panel variation."""
        return self.math("FLOOR", self.mul(coord, float(count)))

    # -- tiling space
    def torus(self, size_u, size_v=None, stretch=(1.0, 1.0), span_v=1.0):
        """UV -> (vector, w) on a 4D flat torus. Tiles in U (and in V if size_v is given).

        size_u/size_v are the real-world size of the texture in metres. `stretch` scales
        the space along U and V, e.g. (1, 0.15) for streaks running along V. When V does
        not tile, span_v is the texture's height in metres.
        """
        su, sv = stretch
        ru = size_u / TAU * su
        au = self.mul(self.u, TAU)
        x = self.mul(self.math("COSINE", au), ru)
        y = self.mul(self.math("SINE", au), ru)
        if size_v:
            rv = size_v / TAU * sv
            av = self.mul(self.v, TAU)
            z = self.mul(self.math("COSINE", av), rv)
            w = self.mul(self.math("SINE", av), rv)
        else:
            z = self.mul(self.v, span_v * sv)  # non-tiling direction: plain metres
            w = 0.0
        return self.xyz(x, y, z), w

    def offset(self, vec, w, by):
        """Shift a torus point so two noises from the same space differ (a 'seed')."""
        n = self.new("ShaderNodeVectorMath", operation="ADD")
        self._set(n.inputs[0], vec)
        n.inputs[1].default_value = (by * 17.31, by * 5.77, by * 11.13)
        return n.outputs[0], self.add(w, by * 7.9)

    def warp(self, vec, w, amount, scale):
        """Distort a torus point with tileable noise (for organic cracks and stains)."""
        _, col = self.noise(vec, w, scale, detail=2.0)
        n = self.new("ShaderNodeVectorMath", operation="MULTIPLY_ADD")
        self._set(n.inputs[0], col)
        n.inputs[1].default_value = (amount, amount, amount)
        self._set(n.inputs[2], vec)
        return n.outputs[0], w

    # -- textures
    def noise(self, vec, w, scale, detail=4.0, rough=0.55, distortion=0.0):
        n = self.new("ShaderNodeTexNoise", noise_dimensions="4D")
        self._set(n.inputs["Vector"], vec)
        self._set(n.inputs["W"], w)
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        n.inputs["Distortion"].default_value = distortion
        return n.outputs["Factor"], n.outputs["Color"]

    def voronoi(self, vec, w, scale, feature="F1", randomness=1.0):
        n = self.new("ShaderNodeTexVoronoi", voronoi_dimensions="4D", feature=feature)
        self._set(n.inputs["Vector"], vec)
        self._set(n.inputs["W"], w)
        n.inputs["Scale"].default_value = scale
        n.inputs["Randomness"].default_value = randomness
        col = n.outputs.get("Color")
        return n.outputs["Distance"], col

    def hash01(self, a, b=0.0, seed=0.0):
        """Pseudo-random 0..1 from integer cell indices (3D noise at far-apart points)."""
        n = self.new("ShaderNodeTexNoise", noise_dimensions="3D")
        self._set(n.inputs["Vector"], self.xyz(self.mul(a, 7.31), self.mul(b, 5.13), seed * 3.7 + 0.5))
        n.inputs["Scale"].default_value = 1.0
        n.inputs["Detail"].default_value = 0.0
        return self.remap(n.outputs["Factor"], 0.3, 0.7)

    # -- colour
    def ramp(self, fac, stops, interp="LINEAR"):
        """stops: [(position, '#hex' or rgba), ...]"""
        n = self.new("ShaderNodeValToRGB")
        cr = n.color_ramp
        cr.interpolation = interp
        while len(cr.elements) > 1:
            cr.elements.remove(cr.elements[-1])
        for i, (pos, col) in enumerate(stops):
            e = cr.elements[0] if i == 0 else cr.elements.new(pos)
            e.position = pos
            e.color = lin(col) if isinstance(col, str) else col
        self._set(n.inputs[0], fac)
        return n.outputs["Color"]

    def mix(self, fac, a, b, blend="MIX"):
        n = self.new("ShaderNodeMix", data_type="RGBA", blend_type=blend, clamp_result=True)
        self._set(self._sock(n.inputs, "Factor", "VALUE"), fac)
        sa = self._sock(n.inputs, "A", "RGBA")
        sb = self._sock(n.inputs, "B", "RGBA")
        self._set(sa, lin(a) if isinstance(a, str) else a)
        self._set(sb, lin(b) if isinstance(b, str) else b)
        return self._sock(n.outputs, "Result", "RGBA")

    def emit(self, color):
        e = self.new("ShaderNodeEmission")
        self._set(e.inputs["Color"], color)
        e.inputs["Strength"].default_value = 1.0
        self.nt.links.new(e.outputs[0], self.out.inputs["Surface"])


# --------------------------------------------------------------------------- baking

def bake_array(build, size=256, supersample=2, samples=6):
    """Bake `build(nb) -> colour socket` to a float sRGB array (size, size, 3).

    Bakes at size*supersample and box-filters down, which keeps fine noise from aliasing.
    """
    sc = reset_scene(samples)
    bpy.ops.mesh.primitive_plane_add(size=1.0)
    obj = bpy.context.active_object
    mat = bpy.data.materials.new("bake")
    if not mat.node_tree:
        mat.use_nodes = True
    obj.data.materials.append(mat)
    nb = NB(mat)
    nb.emit(build(nb))

    big = size * supersample
    img = bpy.data.images.new("bake_target", big, big, alpha=False)
    tex = nb.new("ShaderNodeTexImage")
    tex.image = img
    nb.nt.nodes.active = tex
    for o in sc.objects:
        o.select_set(o == obj)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.bake(type="EMIT")

    px = np.array(img.pixels[:], dtype=np.float32).reshape(big, big, 4)[::-1, :, :3]
    small = Image.fromarray((np.clip(px, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB")
    small = small.resize((size, size), Image.Resampling.BOX)
    return np.asarray(small, dtype=np.float32) / 255.0


def bake_texture(name, build, size=256, supersample=2, colors=256, dither=2.0, samples=6):
    """Bake a procedural material and save it as assets/textures/<name>.png."""
    return finish(name, bake_array(build, size, supersample, samples), colors, dither)


def reduce(rgb, colors=256, dither=2.0):
    """Float sRGB (H, W, 3) -> uint8 with at most `colors` colours and light ordered dither."""
    h, w = rgb.shape[:2]
    b = np.tile(bayer4(), (h // 4 + 1, w // 4 + 1))[:h, :w, None]
    img8 = np.clip(rgb * 255.0 + b * dither, 0, 255).astype(np.uint8)
    pil = Image.fromarray(img8, "RGB")
    pil = pil.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    return np.asarray(pil.convert("RGB"))


# --------------------------------------------------------------------------- pixel + grunge

PIXEL = 3          # one texel becomes a 3 x 3 block: textures are baked at a third of the cell
GRUNGE_COLORS = 40 # small palette per cell, with a heavier ordered dither


def tile_noise(h, w, cells, seed):
    """Smooth value noise that tiles in both directions (bicubic over a 3 x 3 repeat)."""
    rng = np.random.default_rng(seed)
    base = (rng.random((cells, cells)) * 255).astype(np.uint8)
    big = Image.fromarray(np.tile(base, (3, 3)), "L").resize((w * 3, h * 3), Image.Resampling.BICUBIC)
    return np.asarray(big, np.float32)[h:2 * h, w:2 * w] / 255.0


def _smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def grunge(rgb, seed, amount=1.0):
    """Layer grime over a baked texture without burying its detail: broad dirty patches,
    a mottled film, vertical drip streaks, small stains where it is dirtiest, per-texel
    speckle and a few pale scratches, then a slightly sour, desaturated grade.
    Every layer tiles, so tiling cells stay seamless."""
    h, w = rgb.shape[:2]
    rng = np.random.default_rng(seed)
    dirt = tile_noise(h, w, 3, seed)
    film = tile_noise(h, w, 10, seed + 1)
    stain = tile_noise(h, w, 14, seed + 2)
    streak = tile_noise(h, w, 1, seed + 3)                       # coarse in y ...
    streak = np.asarray(Image.fromarray((tile_noise(1, w, 24, seed + 4)[0] * 255).astype(np.uint8)[None].repeat(h, 0), "L"), np.float32) / 255.0 * 0.7 + streak * 0.3
    grime = np.array([0.17, 0.15, 0.11], np.float32)
    out = rgb.copy()
    d = _smooth(0.3, 0.9, dirt)
    a = (0.3 * d * amount)[..., None]
    out = out * (1 - a) + grime * a
    out = out * (1.0 - 0.12 * amount * (film[..., None] - 0.5) * 2.0)
    out = out * (1.0 - (0.16 * amount * _smooth(0.55, 0.85, streak) * (0.4 + 0.6 * d)))[..., None]
    st = _smooth(0.7, 0.8, stain * (0.4 + 0.6 * d)) * (0.6 + 0.4 * film)
    out = out * (1.0 - 0.24 * amount * st)[..., None] + np.array([0.05, 0.04, 0.02], np.float32) * (st * amount * 0.2)[..., None]
    speck = rng.random((h, w)).astype(np.float32)
    out *= (1.0 + 0.09 * amount * (speck[..., None] - 0.5) * 2.0)
    out[speck > 1.0 - 0.01 * amount] *= 0.62
    for _ in range(int(5 * amount)):
        x, y = rng.integers(0, w), rng.integers(0, h)
        dx, dy = rng.choice([-1, 1]), rng.choice([-1, 0, 1])
        for k in range(rng.integers(4, 11)):
            yy, xx = (y + dy * k) % h, (x + dx * k) % w
            out[yy, xx] = out[yy, xx] * 0.72 + 0.28 * np.array([0.62, 0.6, 0.54])
    lum = out.mean(axis=2, keepdims=True)
    out = out * 0.85 + lum * 0.15
    out *= np.array([1.0, 0.985, 0.94], np.float32)
    return np.clip(out, 0, 1)


def pixelate(rgb, factor=PIXEL, keep=0.6):
    """Shrink by `factor` into the chunky texels the game shows. A plain average would wash
    out thin seams, cracks and bolts, so each texel leans `keep` of the way from the block
    average towards whichever block extreme (darkest or brightest) stands out more."""
    h, w = rgb.shape[:2]
    h2, w2 = h // factor, w // factor
    blk = np.clip(rgb[:h2 * factor, :w2 * factor], 0, 1).reshape(h2, factor, w2, factor, 3).transpose(0, 2, 1, 3, 4).reshape(h2, w2, factor * factor, 3)
    avg = blk.mean(axis=2)
    lum = blk @ np.array([0.3, 0.59, 0.11], np.float32)
    lo = np.take_along_axis(blk, lum.argmin(axis=2)[..., None, None], axis=2)[:, :, 0]
    hi = np.take_along_axis(blk, lum.argmax(axis=2)[..., None, None], axis=2)[:, :, 0]
    la = avg @ np.array([0.3, 0.59, 0.11], np.float32)
    dlo = la - lum.min(axis=2)
    dhi = lum.max(axis=2) - la
    ext = np.where((dlo > dhi * 1.15)[..., None], lo, hi)
    return (avg + keep * (ext - avg)).astype(np.float32)


def blocks(img8, factor=PIXEL):
    """Nearest-neighbour upscale: every texel becomes a factor x factor block."""
    return np.repeat(np.repeat(img8, factor, axis=0), factor, axis=1)


def pad(img8, gutter, wrap_x=True, wrap_y=True):
    """Add a gutter around a texture: wrapped along axes that tile, clamped otherwise.
    Stops neighbouring atlas cells bleeding in at lower mip levels."""
    g = gutter
    img8 = np.pad(img8, ((0, 0), (g, g), (0, 0)), mode="wrap" if wrap_x else "edge")
    return np.pad(img8, ((g, g), (0, 0), (0, 0)), mode="wrap" if wrap_y else "edge")


def save_rgb(path, img8):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    Image.fromarray(img8, "RGB").save(path, optimize=True)
    return path


def bayer4():
    m = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]], np.float32)
    return (m + 0.5) / 16.0 - 0.5


def finish(name, rgb, colors=256, dither=2.0, alpha=None, out_dir=None):
    """Palette-reduce an sRGB float image (H, W, 3) and save it as assets/textures/<name>.png.

    `dither` is the ordered-dither amplitude in 8-bit steps (light: 1.5-3).
    """
    out_dir = out_dir or TEX_DIR
    os.makedirs(out_dir, exist_ok=True)
    h, w = rgb.shape[:2]
    b = np.tile(bayer4(), (h // 4 + 1, w // 4 + 1))[:h, :w, None]
    img8 = np.clip(rgb * 255.0 + b * dither, 0, 255).astype(np.uint8)
    pil = Image.fromarray(img8, "RGB")
    pil = pil.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    pil = pil.convert("RGB")
    if alpha is not None:
        pil.putalpha(Image.fromarray((np.clip(alpha, 0, 1) * 255 + 0.5).astype(np.uint8), "L"))
    path = os.path.join(out_dir, name + ".png")
    pil.save(path, optimize=True)
    return path
