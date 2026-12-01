"""Procedural materials for the derelict props kit atlas (med bay, armory, debris, doors,
containers, loot). Same convention as bunker_materials: fn(nb, r, size) -> colour socket,
r = 0 clean / 1 rusted, size = the cell's world size in metres."""
import math

import numpy as np

import bunker_materials as BM
from bunker_materials import painted_metal, grime


def enamel(nb, r, size):
    """Cream enamel paint over steel (med bay furniture)."""
    return painted_metal(nb, size, "#b5ae9b", "#c7c0ac", chips=0.6, rust=0.5, seed=11.0, r=r)


def linen(nb, r, size):
    vec, w = nb.torus(*size)
    weave, _ = nb.noise(*nb.offset(vec, w, 1.0), 70.0, detail=1.0)
    col = nb.ramp(weave, [(0.3, "#9d998d"), (0.7, "#b1ad9f")])
    folds, _ = nb.noise(*nb.offset(vec, w, 2.0), 3.0, detail=3.0)
    col = nb.mix(nb.remap(folds, 0.4, 0.7, 0.0, 0.2), col, "#6f6b61")
    stain, _ = nb.noise(*nb.warp(*nb.offset(vec, w, 5.0), 0.2, 2.0), 1.4, detail=4.0)
    col = nb.mix(nb.remap(stain, 0.55 - 0.1 * r, 0.75, 0.0, 0.45 + 0.3 * r), col, "#7a6542")
    return grime(nb, vec, w, col, 0.15 + 0.3 * r, colour="#3c3528")


def rubble(nb, r, size):
    """Broken concrete chunks: cells with dark cracks between, dust, exposed aggregate."""
    vec, w = nb.torus(*size)
    d, cell = nb.voronoi(vec, w, 6.0)
    edge, _ = nb.voronoi(vec, w, 6.0, feature="DISTANCE_TO_EDGE")
    tone = nb.ramp(cell, [(0.0, "#5b5750"), (0.5, "#6e6a61"), (1.0, "#807b70")])
    col = nb.mix(nb.sub(1.0, nb.smooth(0.01, 0.05, edge)), tone, "#25221e")
    grain, _ = nb.noise(*nb.offset(vec, w, 3.0), 30.0, detail=3.0)
    col = nb.mix(nb.remap(grain, 0.4, 0.7, 0.0, 0.3), col, "#3f3b35")
    dust, _ = nb.noise(*nb.offset(vec, w, 6.0), 2.0, detail=4.0)
    col = nb.mix(nb.remap(dust, 0.5, 0.8, 0.0, 0.35), col, "#9a958a")
    return grime(nb, vec, w, col, 0.2 + 0.3 * r)


def rebar(nb, r, size):
    """Rusty ribbed steel (rebar, beams, scrap)."""
    col = BM.steel(nb, min(1.0, r + 0.7), size)
    ribs = nb.stripes(nb.v, 24, 0.03)
    return nb.mix(nb.mul(ribs, 0.5), col, "#3b2414")


def paper(nb, r, size):
    """Typed pages: yellowed paper, lines of 'text' as broken dark dashes."""
    vec, w = nb.torus(*size)
    base, _ = nb.noise(vec, w, 4.0, detail=4.0)
    col = nb.ramp(base, [(0.3, "#b8b09a"), (0.7, "#cdc5ad")])
    line = nb.stripes(nb.v, 30, 0.012)
    tv, tw = nb.torus(*size, stretch=(1.0, 0.02))
    words, _ = nb.noise(*nb.offset(tv, tw, 2.0), 40.0, detail=1.0)
    col = nb.mix(nb.mul(line, nb.smooth(0.45, 0.5, words)), col, "#3b3833")
    stain, _ = nb.noise(*nb.warp(*nb.offset(vec, w, 5.0), 0.2, 2.0), 3.0, detail=4.0)
    col = nb.mix(nb.remap(stain, 0.55 - 0.1 * r, 0.75, 0.0, 0.5 + 0.3 * r), col, "#8a6a3a")
    return col


def cardboard(nb, r, size):
    vec, w = nb.torus(*size)
    base, _ = nb.noise(vec, w, 3.0, detail=4.0)
    col = nb.ramp(base, [(0.3, "#8a6c45"), (0.7, "#9e7e52")])
    col = nb.mix(nb.mul(nb.stripes(nb.u, 60, 0.02), 0.2), col, "#6e5434")
    tape = nb.sub(1.0, nb.smooth(0.06, 0.07, nb.math("ABSOLUTE", nb.sub(nb.v, 0.5))))
    col = nb.mix(nb.mul(tape, 0.8), col, "#b7a27a")
    return grime(nb, vec, w, col, 0.25 + 0.3 * r, colour="#3e3020")


def gunmetal(nb, r, size):
    return painted_metal(nb, size, "#2b2e30", "#36393b", chips=0.4, rust=0.4, seed=13.0, r=r)


def armory(nb, r, size):
    col = painted_metal(nb, size, "#363c33", "#41483d", chips=0.6, rust=0.5, seed=14.0, r=r)
    band = nb.sub(1.0, nb.smooth(0.03, 0.035, nb.math("ABSOLUTE", nb.sub(nb.v, 0.3))))
    return nb.mix(nb.mul(band, 0.8), col, "#a7a28b")


def tin(nb, r, size):
    vec, w = nb.torus(*size)
    base, _ = nb.noise(vec, w, 6.0, detail=3.0)
    col = nb.ramp(base, [(0.3, "#7d7f7c"), (0.7, "#9a9c98")])
    col = nb.mix(nb.mul(nb.stripes(nb.v, 10, 0.05), 0.35), col, "#5b5d5a")
    rn, _ = nb.noise(*nb.offset(vec, w, 4.0), 5.0, detail=6.0)
    col = nb.mix(nb.smooth(0.62 - 0.12 * r, 0.7 - 0.1 * r, rn), col, "#7a4422")
    return col


def plastic(nb, r, size):
    vec, w = nb.torus(*size)
    base, _ = nb.noise(vec, w, 3.0, detail=2.0)
    col = nb.ramp(base, [(0.3, "#4f6371"), (0.7, "#5c7180")])
    return grime(nb, vec, w, col, 0.2 + 0.3 * r)


def door(nb, r, size):
    """A steel door leaf (fills the cell): grey-green paint, two panels, kick plate."""
    sw, sh = size
    vec, w = nb.torus(sw, None, span_v=sh)
    col = painted_metal(nb, (sw, sw), "#4c5449", "#58614f", chips=0.6, rust=0.5, seed=15.0, r=r)
    pu = nb.math("MINIMUM", nb.u, nb.sub(1.0, nb.u))
    frame = nb.sub(1.0, nb.smooth(0.08, 0.09, pu))
    pv1 = nb.math("ABSOLUTE", nb.sub(nb.v, 0.62))
    pv2 = nb.math("ABSOLUTE", nb.sub(nb.v, 0.27))
    panel = nb.math("MAXIMUM", nb.sub(1.0, nb.smooth(0.18, 0.19, pv1)), nb.sub(1.0, nb.smooth(0.12, 0.13, pv2)))
    inset = nb.mul(panel, nb.sub(1.0, frame))
    col = nb.mix(nb.mul(inset, 0.25), col, "#2c312a")
    kick = nb.sub(1.0, nb.smooth(0.075, 0.08, nb.v))
    col = nb.mix(kick, col, "#5b5d58")
    return nb.mix(nb.mul(nb.sub(1.0, nb.smooth(0.0, 0.15, nb.v)), 0.3 + 0.2 * r), col, "#2a261f")


def canvas(nb, r, size):
    vec, w = nb.torus(*size)
    weave, _ = nb.noise(*nb.offset(vec, w, 1.0), 50.0, detail=1.0)
    col = nb.ramp(weave, [(0.3, "#4d5134"), (0.7, "#5a5e3e")])
    return grime(nb, vec, w, col, 0.25 + 0.3 * r, colour="#2d2a1e")


# --------------------------------------------------------------------------- drawn sheets

def _hex(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)


def _rust(out, r, px, seed):
    if r <= 0:
        return out
    from PIL import Image
    rng = np.random.default_rng(seed)
    small = Image.fromarray((rng.random((px // 16, px // 16)) * 255).astype(np.uint8), "L")
    noise = np.asarray(small.resize((px, px), Image.Resampling.BICUBIC), np.float32) / 255.0
    amt = np.clip((noise - 0.6) * 3.0, 0.0, 0.7)[..., None]
    return out * (1 - amt) + _hex("#5e4127") * amt


def labels(r, px):
    """0 first-aid sign (white cross on green), 1 food-can label, 2 battery wrap, 3 filter label."""
    h = px // 2
    out = np.zeros((px, px, 3), np.float32)
    yy, xx = np.mgrid[0:h, 0:h].astype(np.float32) / (h - 1)
    a = np.tile(_hex("#1d6b3c"), (h, h, 1))
    cross = ((np.abs(xx - 0.5) < 0.12) & (np.abs(yy - 0.5) < 0.34)) | ((np.abs(yy - 0.5) < 0.12) & (np.abs(xx - 0.5) < 0.34))
    a[cross] = _hex("#e9e6dc")
    out[:h, :h] = a
    b = np.tile(_hex("#c9b98f"), (h, h, 1))
    b[(yy > 0.3) & (yy < 0.7)] = _hex("#8e2a1f")
    b[(yy > 0.42) & (yy < 0.58) & (xx > 0.15) & (xx < 0.85)] = _hex("#e2d8bb")
    out[:h, h:] = b
    c = np.tile(_hex("#1b1b1a"), (h, h, 1))
    c[yy < 0.22] = _hex("#9a6a2e")
    c[(yy > 0.5) & (yy < 0.56)] = _hex("#d9d4c6")
    out[h:, :h] = c
    d = np.tile(_hex("#4a4f35"), (h, h, 1))
    d[(yy > 0.35) & (yy < 0.65)] = _hex("#dcd6c2")
    d[(yy > 0.45) & (yy < 0.55) & (xx > 0.2) & (xx < 0.8)] = _hex("#2b2e22")
    out[h:, h:] = d
    return _rust(out, r, px, 3)


def cards(r, px):
    """0 red keycard, 1 blue keycard, 2 green keycard, 3 logbook cover."""
    h = px // 2
    out = np.zeros((px, px, 3), np.float32)
    yy, xx = np.mgrid[0:h, 0:h].astype(np.float32) / (h - 1)
    for i, colour in enumerate(("#a32a20", "#2c4e9a", "#2f7d3c")):
        c = np.tile(_hex(colour), (h, h, 1))
        c[(yy > 0.12) & (yy < 0.24)] = _hex("#1b1b1a")                          # mag stripe
        c[(xx > 0.1) & (xx < 0.3) & (yy > 0.45) & (yy < 0.65)] = _hex("#c2a24a")   # chip
        c[(xx > 0.42) & (xx < 0.9) & (yy > 0.5) & (yy < 0.56)] = _hex("#e7e2d6")
        c[(xx > 0.42) & (xx < 0.75) & (yy > 0.64) & (yy < 0.7)] = _hex("#e7e2d6")
        out[(i // 2) * h:(i // 2 + 1) * h, (i % 2) * h:(i % 2 + 1) * h] = c
    b = np.tile(_hex("#4a1f1a"), (h, h, 1))
    b[(xx > 0.2) & (xx < 0.8) & (yy > 0.3) & (yy < 0.45)] = _hex("#d8ceb0")
    b[(xx > 0.28) & (xx < 0.72) & (yy > 0.35) & (yy < 0.4)] = _hex("#3a302a")
    b[xx < 0.07] = _hex("#2c1310")
    out[h:, h:] = b
    return _rust(out, r, px, 5)
