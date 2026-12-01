"""Procedural Blender materials for the bunker kit atlas.

Every function is `fn(nb, r, size) -> colour socket` where `r` is the condition (0 = clean,
1 = rusted) and `size` is the cell's real-world size in metres (w, h). Tiling cells use
nb.torus(w, h), so the texture repeats exactly once per cell and neighbouring kit pieces
line up without seams.
"""
import math

import numpy as np


# --------------------------------------------------------------------------- shared bits

def concrete_base(nb, vec, w, lo="#6a665e", mid="#77736a", hi="#837e74"):
    broad, _ = nb.noise(vec, w, 1.3, detail=6.0, rough=0.6)
    col = nb.ramp(broad, [(0.32, lo), (0.5, mid), (0.68, hi)])
    grain, _ = nb.noise(*nb.offset(vec, w, 2.0), 26.0, detail=3.0, rough=0.7)
    return nb.mix(nb.remap(grain, 0.4, 0.7, 0.0, 0.25), col, "#4d4943")


def grime(nb, vec, w, col, amount, seed=9.0, colour="#2c2a25"):
    g, _ = nb.noise(*nb.offset(vec, w, seed), 1.2, detail=3.0)
    return nb.mix(nb.remap(g, 0.45, 0.75, 0.0, amount), col, colour)


def painted_metal(nb, size, paint_lo, paint_hi, chips=0.7, rust=0.6, seed=0.0, r=0.0):
    """Painted steel: mottled paint, fine scratches, chips to bare steel, rust halos."""
    sw, sh = size
    chips = chips + 0.6 * r
    rust = rust + 0.8 * r
    vec, w = nb.torus(sw, sh)
    vec, w = nb.offset(vec, w, seed)
    mott, _ = nb.noise(vec, w, 3.0, detail=5.0)
    paint = nb.ramp(mott, [(0.35, paint_lo), (0.65, paint_hi)])

    scv, scw = nb.torus(sw, sh, stretch=(0.05, 1.0))
    scr, _ = nb.noise(*nb.offset(scv, scw, seed + 2.0), 28.0, detail=2.0)
    line = nb.sub(1.0, nb.smooth(0.004, 0.012, nb.math("ABSOLUTE", nb.sub(scr, 0.5))))
    smask, _ = nb.noise(*nb.offset(vec, w, 3.0), 2.0, detail=2.0)
    paint = nb.mix(nb.mul(line, nb.mul(nb.smooth(0.55, 0.7, smask), 0.4)), paint, "#6a6b5c")

    cn, _ = nb.noise(*nb.offset(vec, w, 5.0), 4.0, detail=8.0, rough=0.62)
    t = 0.74 - chips * 0.06
    chip = nb.smooth(t - 0.02, t, cn)
    halo = nb.smooth(t - 0.08 - rust * 0.05, t, cn)
    paint = nb.mix(nb.mul(nb.sub(halo, chip), min(0.95, rust * 0.6)), paint, "#6b3d21")
    steel, _ = nb.noise(*nb.offset(vec, w, 7.0), 12.0, detail=3.0)
    bare = nb.ramp(steel, [(0.3, "#34332f"), (0.7, "#4a4842")])
    if r > 0:
        rn, _ = nb.noise(*nb.offset(vec, w, 8.0), 9.0, detail=4.0)
        bare = nb.mix(nb.smooth(0.4, 0.6, rn), bare, "#6e3a1c")
        sv, sw2 = nb.torus(sw, sh, stretch=(1.0, 0.1))
        st, _ = nb.noise(*nb.offset(sv, sw2, seed + 6.0), 10.0, detail=3.0)
        paint = nb.mix(nb.mul(nb.smooth(0.55, 0.72, st), 0.55 * r), paint, "#5e3519")
    col = nb.mix(chip, paint, bare)
    return grime(nb, vec, w, col, 0.25 + 0.25 * r)


# --------------------------------------------------------------------------- structure

def floor(nb, r, size):
    """Poured slab: tone, aggregate, stains, hairline cracks, a joint line on the cell edge."""
    vec, w = nb.torus(*size)
    broad, _ = nb.noise(vec, w, 1.1, detail=6.0, rough=0.6)
    col = nb.ramp(broad, [(0.32, "#59554d"), (0.5, "#6a665c"), (0.68, "#78736a")])
    grain, _ = nb.noise(*nb.offset(vec, w, 3.0), 22.0, detail=3.0, rough=0.7)
    col = nb.mix(nb.remap(grain, 0.38, 0.7, 0.0, 0.32), col, "#46423c")

    d, cell = nb.voronoi(vec, w, 38.0)
    speck = nb.sub(1.0, nb.smooth(0.07, 0.16, d))
    light = nb.math("GREATER_THAN", cell, 0.55)
    col = nb.mix(nb.mul(nb.mul(speck, light), 0.45), col, "#8d887d")
    col = nb.mix(nb.mul(nb.mul(speck, nb.sub(1.0, light)), 0.35), col, "#3f3b35")

    v3, w3 = nb.warp(*nb.offset(vec, w, 7.0), 0.25, 1.5)
    stain, _ = nb.noise(v3, w3, 0.55, detail=3.0)
    col = nb.mix(nb.remap(stain, 0.5 - 0.08 * r, 0.72, 0.0, 0.5 + 0.3 * r), col, "#3a342b")

    v4, w4 = nb.warp(*nb.offset(vec, w, 11.0), 0.12, 2.0)
    edge, _ = nb.voronoi(v4, w4, 1.0 + 0.6 * r, feature="DISTANCE_TO_EDGE")
    crack = nb.sub(1.0, nb.smooth(0.003, 0.011 + 0.006 * r, edge))
    mask, _ = nb.noise(*nb.offset(vec, w, 13.0), 0.9, detail=2.0)
    col = nb.mix(nb.mul(crack, nb.smooth(0.52 - 0.12 * r, 0.62, mask)), col, "#2b2824")
    if r > 0:
        rust, _ = nb.noise(*nb.warp(*nb.offset(vec, w, 15.0), 0.3, 1.0), 1.4, detail=5.0)
        col = nb.mix(nb.mul(nb.smooth(0.6, 0.72, rust), 0.6 * r), col, "#5d3a1f")
        eff, _ = nb.noise(*nb.offset(vec, w, 17.0), 2.2, detail=6.0)
        col = nb.mix(nb.mul(nb.smooth(0.64, 0.74, eff), 0.35 * r), col, "#a9a598")

    joint = nb.math("MAXIMUM", nb.edge_line(nb.u, 0.012), nb.edge_line(nb.v, 0.012))
    return nb.mix(nb.mul(joint, 0.85), col, "#302d29")


def wall(nb, r, size):
    """Painted concrete, 2 m wide x 3 m tall: green dado to 1.1 m, off-white above."""
    sw, sh = size
    vec, w = nb.torus(sw, None, span_v=sh)
    concrete = concrete_base(nb, vec, w)
    tone, _ = nb.noise(*nb.offset(vec, w, 1.0), 1.6, detail=4.0)
    lower = nb.ramp(tone, [(0.35, "#465544"), (0.65, "#536250")])
    upper = nb.ramp(tone, [(0.35, "#96938a"), (0.65, "#a6a396")] if r == 0 else [(0.35, "#8c8676"), (0.65, "#9c9683")])
    band = nb.smooth(0.364, 0.368, nb.v)
    paint = nb.mix(band, lower, upper)
    stripe = nb.sub(1.0, nb.smooth(0.006, 0.009, nb.math("ABSOLUTE", nb.sub(nb.v, 0.372))))
    paint = nb.mix(stripe, paint, "#27302a")

    chip_n, _ = nb.noise(*nb.offset(vec, w, 5.0), 3.2, detail=8.0, rough=0.62)
    chip_n = nb.add(chip_n, nb.mul(nb.sub(1.0, nb.v), 0.07 + 0.05 * r))
    t = 0.68 - 0.06 * r
    chip = nb.smooth(t - 0.02, t, chip_n)
    rim = nb.mul(nb.smooth(t - 0.06, t - 0.02, chip_n), nb.sub(1.0, chip))
    paint = nb.mix(nb.mul(rim, 0.5), paint, "#2f2f2a")
    col = nb.mix(chip, paint, concrete)
    col = grime(nb, vec, w, col, 0.28 + 0.2 * r, colour="#3a362e")

    sv, sw2 = nb.torus(sw, None, stretch=(1.0, 0.1), span_v=sh)
    streak, _ = nb.noise(*nb.offset(sv, sw2, 4.0), 9.0, detail=3.0)
    smask, _ = nb.noise(*nb.offset(vec, w, 6.0), 1.2, detail=2.0)
    s_amt = nb.mul(nb.mul(nb.smooth(0.52, 0.68, streak), nb.smooth(0.45 - 0.15 * r, 0.65, smask)),
                   nb.remap(nb.v, 0.25, 1.0, 0.1, 0.55 + 0.3 * r))
    col = nb.mix(s_amt, col, "#55462f" if r == 0 else "#5a3a1e")
    if r > 0:
        mold, _ = nb.noise(*nb.warp(*nb.offset(vec, w, 21.0), 0.2, 2.0), 1.8, detail=7.0)
        col = nb.mix(nb.mul(nb.mul(nb.smooth(0.6, 0.7, mold), nb.remap(nb.v, 0.0, 0.5, 0.8, 0.0)), r), col, "#2a3022")
    floor_grime = nb.mul(nb.sub(1.0, nb.smooth(0.0, 0.07 + 0.08 * r, nb.v)), 0.6)
    return nb.mix(floor_grime, col, "#302b24")


def ceiling(nb, r, size):
    """Board-formed concrete: 8 boards per cell, seams, grain, water rings."""
    vec, w = nb.torus(*size)
    col = concrete_base(nb, vec, w, "#66645e", "#72706a", "#7e7c75")
    board = nb.hash01(nb.cell(nb.u, 8), 0.0, 4.0)
    col = nb.mix(nb.remap(board, 0.0, 1.0, 0.0, 0.22), col, "#55534d")
    gv, gw = nb.torus(*size, stretch=(1.0, 0.08))
    grain, _ = nb.noise(*nb.offset(gv, gw, 3.0), 16.0, detail=4.0)
    col = nb.mix(nb.remap(grain, 0.45, 0.65, 0.0, 0.18), col, "#4a4843")
    col = nb.mix(nb.mul(nb.stripes(nb.u, 8, 0.006), 0.7), col, "#3a3834")
    wv, ww = nb.warp(*nb.offset(vec, w, 8.0), 0.2, 1.4)
    wet, _ = nb.noise(wv, ww, 0.6, detail=3.0)
    ring = nb.mul(nb.smooth(0.56, 0.585, wet), nb.sub(1.0, nb.smooth(0.585, 0.61, wet)))
    col = nb.mix(nb.remap(wet, 0.55 - 0.08 * r, 0.75, 0.0, 0.3 + 0.3 * r), col, "#4b4234")
    col = nb.mix(nb.mul(ring, 0.6 + 0.3 * r), col, "#3d3427")
    return col


def concrete(nb, r, size):
    """Raw cast concrete (stairs, pillars), with form-tie holes."""
    vec, w = nb.torus(*size)
    col = concrete_base(nb, vec, w, "#605d56", "#6d6a62", "#7a766d")
    tu = nb.mul(nb.sub(nb.math("FRACT", nb.mul(nb.u, 4.0)), 0.5), size[0] / 4.0)
    tv = nb.mul(nb.sub(nb.math("FRACT", nb.mul(nb.v, 4.0)), 0.5), size[1] / 4.0)
    hole = nb.sub(1.0, nb.smooth(0.012, 0.018, nb.math("SQRT", nb.add(nb.mul(tu, tu), nb.mul(tv, tv)))))
    col = nb.mix(nb.mul(hole, 0.8), col, "#2f2d29")
    col = grime(nb, vec, w, col, 0.3 + 0.3 * r)
    if r > 0:
        st, _ = nb.noise(*nb.offset(vec, w, 5.0), 1.0, detail=4.0)
        col = nb.mix(nb.mul(nb.smooth(0.58, 0.7, st), 0.5 * r), col, "#4e3a24")
    return col


# --------------------------------------------------------------------------- metals

def olive(nb, r, size):
    return painted_metal(nb, size, "#434830", "#535839", seed=1.0, r=r)


def machine(nb, r, size):
    """Machinery paint: dark green with panel seams every 0.5 m and oily patches."""
    col = painted_metal(nb, size, "#33402f", "#3f4c39", chips=0.5, rust=0.5, seed=3.0, r=r)
    seams = nb.math("MAXIMUM", nb.stripes(nb.u, 3, 0.006), nb.stripes(nb.v, 3, 0.006))
    col = nb.mix(nb.mul(seams, 0.75), col, "#1d241b")
    vec, w = nb.torus(*size)
    oil, _ = nb.noise(*nb.offset(vec, w, 12.0), 2.5, detail=4.0)
    return nb.mix(nb.mul(nb.smooth(0.6, 0.7, oil), 0.5), col, "#151712")


def yellow(nb, r, size):
    """The 'you can use this' paint: worn safety yellow."""
    return painted_metal(nb, size, "#b88f1c", "#cfa52b", chips=0.9, rust=0.4, seed=4.0, r=r)


def red(nb, r, size):
    return painted_metal(nb, size, "#7a1f17", "#93281d", chips=0.8, rust=0.5, seed=6.0, r=r)


def steel(nb, r, size):
    """Bare steel (pipes, rails, machine parts): mill streaks, rust blotches."""
    vec, w = nb.torus(*size)
    base, _ = nb.noise(vec, w, 2.5, detail=5.0)
    col = nb.ramp(base, [(0.3, "#575a58"), (0.7, "#6d706d")])
    mv, mw = nb.torus(*size, stretch=(0.04, 1.0))
    mill, _ = nb.noise(*nb.offset(mv, mw, 2.0), 22.0, detail=2.0)
    col = nb.mix(nb.remap(mill, 0.4, 0.6, 0.0, 0.25), col, "#4a4c4a")
    rn, _ = nb.noise(*nb.offset(vec, w, 4.0), 3.0, detail=7.0, rough=0.65)
    col = nb.mix(nb.smooth(0.6 - 0.12 * r, 0.66 - 0.1 * r, rn), col, "#6a3b1e")
    col = nb.mix(nb.smooth(0.67 - 0.12 * r, 0.74 - 0.1 * r, rn), col, "#8b5327")
    return grime(nb, vec, w, col, 0.2 + 0.2 * r)


def hazard(nb, r, size):
    """Yellow/black diagonal stripes, 4 per metre (tiles), worn at the edges of stripes."""
    vec, w = nb.torus(*size)
    diag = nb.math("FRACT", nb.mul(nb.add(nb.mul(nb.u, size[0]), nb.mul(nb.v, size[1])), 4.0))
    col = nb.ramp(nb.smooth(0.48, 0.52, diag), [(0.0, "#c29a26"), (1.0, "#1c1b19")])
    hn, _ = nb.noise(*nb.offset(vec, w, 4.0), 5.0, detail=7.0)
    t = 0.66 - 0.08 * r
    col = nb.mix(nb.smooth(t - 0.03, t, hn), col, "#3d3c38")
    if r > 0:
        col = nb.mix(nb.mul(nb.smooth(t - 0.1, t - 0.03, hn), 0.6 * r), col, "#6b3d21")
    return grime(nb, vec, w, col, 0.3 + 0.2 * r)


def blastdoor(nb, r, size):
    """One door leaf face (fills the cell): panels, rivet rows, hazard band, rust streaks."""
    sw, sh = size
    vec, w = nb.torus(sw, None, span_v=sh)
    tone, _ = nb.noise(vec, w, 2.0, detail=5.0)
    col = nb.ramp(tone, [(0.3, "#4f524f"), (0.7, "#626561")])
    panel = nb.math("MAXIMUM", nb.stripes(nb.v, 3, 0.006), nb.edge_line(nb.u, 0.03))
    col = nb.mix(nb.mul(panel, 0.8), col, "#2a2b29")
    ru = nb.mul(nb.sub(nb.math("FRACT", nb.mul(nb.u, 12.0)), 0.5), sw / 12.0)
    rv = nb.mul(nb.sub(nb.math("FRACT", nb.add(nb.mul(nb.v, 3.0), 0.5)), 0.5), sh / 3.0)
    rv = nb.sub(nb.math("ABSOLUTE", rv), 0.35)
    rd = nb.math("SQRT", nb.add(nb.mul(ru, ru), nb.mul(rv, rv)))
    rivet = nb.sub(1.0, nb.smooth(0.011, 0.016, rd))
    col = nb.mix(rivet, col, "#7a7c77")
    col = nb.mix(nb.mul(nb.sub(1.0, nb.smooth(0.016, 0.022, rd)), nb.sub(1.0, rivet)), col, "#2b2c2a")
    diag = nb.math("FRACT", nb.mul(nb.add(nb.mul(nb.u, sw), nb.mul(nb.v, sh)), 1.0 / 0.3))
    hz = nb.ramp(nb.smooth(0.49, 0.51, diag), [(0.0, "#c29a26"), (1.0, "#1c1b19")])
    band = nb.sub(1.0, nb.smooth(0.118, 0.122, nb.v))
    hn, _ = nb.noise(*nb.offset(vec, w, 4.0), 5.0, detail=7.0)
    hz = nb.mix(nb.smooth(0.62 - 0.06 * r, 0.66 - 0.06 * r, hn), hz, "#3d3c38")
    col = nb.mix(band, col, hz)
    sv, sw2 = nb.torus(sw, None, stretch=(1.0, 0.08), span_v=sh)
    streak, _ = nb.noise(*nb.offset(sv, sw2, 6.0), 10.0, detail=3.0)
    smask, _ = nb.noise(*nb.offset(vec, w, 8.0), 1.4, detail=2.0)
    col = nb.mix(nb.mul(nb.mul(nb.smooth(0.55, 0.7, streak), nb.smooth(0.42 - 0.15 * r, 0.62, smask)), 0.7 + 0.3 * r), col, "#6a3c1f")
    return nb.mix(nb.mul(nb.sub(1.0, nb.smooth(0.0, 0.2, nb.v)), 0.35 + 0.2 * r), col, "#2a261f")


# --------------------------------------------------------------------------- soft stuff

def crate(nb, r, size):
    """One crate face (fills the cell): four painted planks inside a frame."""
    vec, w = nb.torus(1.0, 1.0)
    plank = nb.hash01(nb.cell(nb.v, 4), 0.0, 2.0)
    gv, gw = nb.torus(1.0, 1.0, stretch=(0.08, 1.0))
    grain, _ = nb.noise(*nb.offset(gv, gw, 1.0), 26.0, detail=4.0)
    wood = nb.ramp(nb.add(nb.mul(grain, 0.7), nb.mul(plank, 0.3)), [(0.3, "#5e4329"), (0.7, "#86643f")])
    paint = nb.ramp(plank, [(0.0, "#555737"), (1.0, "#63653f")])
    paint = nb.mix(nb.remap(grain, 0.4, 0.7, 0.0, 0.2), paint, "#3f402a")
    fu = nb.math("MINIMUM", nb.u, nb.sub(1.0, nb.u))
    fv = nb.math("MINIMUM", nb.v, nb.sub(1.0, nb.v))
    fm = nb.math("MINIMUM", fu, fv)
    frame = nb.sub(1.0, nb.smooth(0.085, 0.095, fm))
    paint = nb.mix(nb.mul(frame, 0.6), paint, "#4a4c30")
    gaps = nb.mul(nb.stripes(nb.v, 4, 0.012), nb.sub(1.0, frame))
    edge = nb.sub(1.0, nb.smooth(0.0, 0.02, nb.math("ABSOLUTE", nb.sub(fm, 0.09))))
    wear_n, _ = nb.noise(*nb.offset(vec, w, 3.0), 5.0, detail=6.0)
    wear = nb.smooth(0.62 - 0.08 * r, 0.66 - 0.08 * r,
                     nb.add(wear_n, nb.mul(nb.sub(1.0, nb.smooth(0.0, 0.05, fm)), 0.2)))
    col = nb.mix(wear, paint, wood)
    col = nb.mix(nb.mul(gaps, 0.9), col, "#1f1a13")
    col = nb.mix(nb.mul(edge, 0.7), col, "#2a2418")
    return grime(nb, vec, w, col, 0.2 + 0.35 * r, colour="#241e15")


def fabric(nb, r, size):
    """Mattress ticking: off-white with grey-blue pinstripes, stains."""
    vec, w = nb.torus(*size)
    stripe = nb.stripes(nb.u, 24, 0.012)
    weave, _ = nb.noise(*nb.offset(vec, w, 1.0), 60.0, detail=1.0)
    col = nb.ramp(weave, [(0.3, "#8e8a7c"), (0.7, "#a39f90")])
    col = nb.mix(nb.mul(stripe, 0.8), col, "#4f5a66")
    stain, _ = nb.noise(*nb.warp(*nb.offset(vec, w, 5.0), 0.2, 2.0), 1.6, detail=4.0)
    col = nb.mix(nb.remap(stain, 0.55 - 0.1 * r, 0.75, 0.0, 0.45 + 0.3 * r), col, "#6e5c3c")
    return grime(nb, vec, w, col, 0.18 + 0.3 * r, colour="#3c3528")


def rubber(nb, r, size):
    vec, w = nb.torus(*size)
    n, _ = nb.noise(vec, w, 18.0, detail=3.0)
    col = nb.ramp(n, [(0.3, "#161616"), (0.7, "#242423")])
    return grime(nb, vec, w, col, 0.25 + 0.25 * r, colour="#3a352c")


def wood(nb, r, size):
    """Planks for bench tops and shelving: 5 boards, grain along U."""
    vec, w = nb.torus(*size)
    board = nb.hash01(nb.cell(nb.v, 5), 0.0, 7.0)
    gv, gw = nb.torus(*size, stretch=(0.07, 1.0))
    grain, _ = nb.noise(*nb.offset(gv, gw, 2.0), 30.0, detail=5.0)
    col = nb.ramp(nb.add(nb.mul(grain, 0.65), nb.mul(board, 0.35)), [(0.25, "#4a3220"), (0.75, "#7a5634")])
    col = nb.mix(nb.mul(nb.stripes(nb.v, 5, 0.01), 0.85), col, "#1e150d")
    return grime(nb, vec, w, col, 0.22 + 0.3 * r, colour="#2a2117")


# --------------------------------------------------------------------------- decals (numpy)

def decals(r, px):
    """2 x 2 sheet of small signs, drawn as arrays (sRGB float, px x px).

    0 gauge face, 1 general warning, 2 electrical warning, 3 radiation trefoil.
    """
    h = px // 2
    out = np.zeros((px, px, 3), np.float32)
    yy, xx = np.mgrid[0:h, 0:h].astype(np.float32)
    c = (h - 1) / 2.0
    dx, dy = (xx - c) / c, (yy - c) / c
    rr = np.sqrt(dx * dx + dy * dy)
    ang = np.arctan2(dy, dx)

    def col(hexs):
        hexs = hexs.lstrip("#")
        return np.array([int(hexs[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)

    # 0: gauge face: cream dial, ticks over 270 degrees, red zone, bezel
    g = np.tile(col("#2a2b28"), (h, h, 1))
    dial = rr < 0.86
    g[dial] = col("#cfc7ad")
    a = (ang + math.pi * 1.25) % (2 * math.pi)  # 0 at bottom-left, sweeping clockwise
    t = a / (1.5 * math.pi)
    sweep = (t >= 0) & (t <= 1)
    major = sweep & (np.abs(((t * 10) + 0.5) % 1 - 0.5) < 0.05) & (rr > 0.62) & (rr < 0.8)
    minor = sweep & (np.abs(((t * 40) + 0.5) % 1 - 0.5) < 0.12) & (rr > 0.7) & (rr < 0.8)
    g[minor | major] = col("#1b1a17")
    g[sweep & (t > 0.8) & (rr > 0.64) & (rr < 0.7)] = col("#a3241a")
    g[rr < 0.07] = col("#1b1a17")
    out[:h, :h] = g

    def sign(fg, glyph):
        s = np.tile(col("#22231f"), (h, h, 1))
        tri = (yy > h * 0.12) & (yy < h * 0.88) & (np.abs(xx - c) < (yy - h * 0.12) * 0.62)
        s[tri] = col("#c79d24")
        inner = (yy > h * 0.24) & (yy < h * 0.8) & (np.abs(xx - c) < (yy - h * 0.24) * 0.62 - 2)
        s[tri & ~inner] = col("#1b1a17")
        s[glyph] = col(fg)
        return s

    bang = ((np.abs(xx - c) < h * 0.04) & (yy > h * 0.36) & (yy < h * 0.62)) | \
        (((xx - c) ** 2 + (yy - h * 0.71) ** 2) < (h * 0.045) ** 2)
    out[:h, h:] = sign("#1b1a17", bang)
    bolt_y = (yy - h * 0.34) / (h * 0.44)
    bolt_x = np.where(bolt_y < 0.5, 0.15 - bolt_y * 0.5, 0.25 - (bolt_y - 0.5) * 0.6) * h * 0.5
    bolt = (bolt_y > 0) & (bolt_y < 1) & (np.abs((xx - c) - bolt_x) < h * 0.05)
    out[h:, :h] = sign("#1b1a17", bolt)
    tre = np.tile(col("#c79d24"), (h, h, 1))
    blade = (rr > 0.2) & (rr < 0.72) & (np.cos(3 * (ang + math.pi / 2)) > 0.5)
    tre[blade | (rr < 0.13)] = col("#1b1a17")
    tre[(rr > 0.86)] = col("#22231f")
    out[h:, h:] = tre

    if r > 0:
        from PIL import Image
        rng = np.random.default_rng(7)
        small = Image.fromarray((rng.random((px // 16, px // 16)) * 255).astype(np.uint8), "L")
        noise = np.asarray(small.resize((px, px), Image.Resampling.BICUBIC), np.float32) / 255.0
        fine = rng.random((px, px)) * 0.25
        amt = np.clip((noise + fine - 0.62) * 3.0, 0.0, 0.8)[..., None]
        out = out * (1 - amt) + col("#6b3d21") * amt * 0.9 + out * amt * 0.1
    return out
