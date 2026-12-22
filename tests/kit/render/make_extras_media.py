# The extra styles' textures (Media\Case*.tga, CaseExtras.lua): Titan Lock's disc and rune rings,
# Steel Iris's blade and Mosaic's gilded tile. Drawn four times as large with numpy and shrunk.
# Run: python make_extras_media.py <addon root> <preview dir>
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT, PREVIEW = sys.argv[1], sys.argv[2]
OUT = os.path.join(ROOT, "Media")
SS = 4


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def save(rgba, name, size):
    """rgba: float array (n x n x 4), straight alpha; shrunk premultiplied, so edges keep their color."""
    a = rgba[..., 3:4]
    pre = np.concatenate([rgba[..., :3] * a, a], axis=-1).astype(np.float32)
    small = np.stack([np.asarray(Image.fromarray(pre[..., k], "F").resize((size, size), Image.Resampling.LANCZOS)) for k in range(4)], axis=-1)
    alpha = np.clip(small[..., 3:4], 0, 1)
    rgb = np.where(alpha > 1e-3, small[..., :3] / np.maximum(alpha, 1e-3), 0)
    out = np.concatenate([np.clip(rgb, 0, 1), alpha], axis=-1)
    # the color runs on under the clear parts (their alpha is 0), so filtering never darkens an edge
    solid = alpha[..., 0] > 1e-3
    if not solid.all():
        fill = np.array([out[..., k][solid].mean() if solid.any() else 1 for k in range(3)])
        out[~solid, :3] = fill
    img = Image.fromarray((out * 255 + 0.5).astype(np.uint8), "RGBA")
    img.save(os.path.join(OUT, name + ".tga"))
    big = Image.new("RGBA", (size, size), (34, 31, 30, 255))
    big.alpha_composite(img)
    big.convert("RGB").resize((max(256, size), max(256, size)), Image.Resampling.LANCZOS).save(os.path.join(PREVIEW, name + ".png"))
    print("%-16s %4d px  %d KB" % (name, size, (size * size * 4) // 1024))


def polar(n):
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    x = (xx + 0.5 - n / 2) / (n / 2)
    y = -(yy + 0.5 - n / 2) / (n / 2)
    return x, y, np.hypot(x, y), np.arctan2(y, x)


# --- Titan Lock -------------------------------------------------------------------------------------------
# The disc's rings, as parts of its radius: outer, middle, core. CaseExtras.lua turns the runes only;
# the metal and its light stay where they are, as a turning ring's do.
RINGS = ((0.735, 0.975), (0.475, 0.705), (0.0, 0.445))


def titan_disc(size=256):
    n = size * SS
    x, y, r, a = polar(n)
    rng = np.random.default_rng(12)
    dark, mid, light = np.array((0.20, 0.135, 0.075)), np.array((0.56, 0.41, 0.215)), np.array((1.0, 0.86, 0.56))
    # turned metal: two bright sectors, finely brushed along the circles
    sheen = 0.5 + 0.5 * np.cos(2 * (a - math.radians(118)))
    fine = np.interp(r, np.linspace(0, 1.5, 900), rng.normal(0, 1, 900))
    lum = 0.30 + 0.34 * sheen ** 2.2 + 0.035 * fine
    alpha = np.zeros_like(r)
    aa = 2.0 / n * 2
    for lo, hi in RINGS:
        body = smoothstep(lo - aa, lo + aa, r) * (1 - smoothstep(hi - aa, hi + aa, r)) if lo > 0 else 1 - smoothstep(hi - aa, hi + aa, r)
        alpha = np.maximum(alpha, body)
        # a chamfer along both rims, lit from above
        for edge, sign in ((hi, 1), (lo, -1)):
            if edge <= 0:
                continue
            d = np.abs(r - edge)
            rim = np.exp(-(d / 0.014) ** 2)
            lit = 0.5 + 0.5 * np.sin(a) * sign
            lum += rim * (0.62 * lit - 0.26 * (1 - lit))
        # and a fine line inside it
        for edge, step in ((hi, -0.032), (lo, 0.032)):
            if edge <= 0:
                continue
            lum -= 0.20 * np.exp(-((r - edge - step) / 0.0045) ** 2)
    # the core's boss: a dome with a ring round it
    dome = np.clip(1 - (r / 0.445) ** 2, 0, 1)
    lit = np.clip(0.55 + 0.75 * (y * 0.8 - x * 0.35) / 0.445, 0, 1)
    core = 1 - smoothstep(0.43, 0.445, r)
    lum = lum * (1 - 0.55 * core) + core * 0.55 * (0.22 + 0.55 * lit * (0.35 + 0.65 * dome))
    lum = np.clip(lum, 0, 1.15)
    rgb = np.where(lum[..., None] < 0.5, dark + (mid - dark) * (lum[..., None] / 0.5), mid + (light - mid) * ((lum[..., None] - 0.5) / 0.5))
    # what's between the rings: a dark well
    well = (1 - alpha) * (1 - smoothstep(0.965, 0.985, r))
    rgb = rgb * alpha[..., None] + np.array((0.035, 0.028, 0.025)) * (1 - alpha[..., None])
    total = np.clip(alpha + well, 0, 1)
    # a soft shadow round it, on the gates
    shadow = np.exp(-np.clip(r - 0.965, 0, 9) / 0.018) * 0.0 + (1 - smoothstep(0.95, 1.0, r)) * 0.55
    a_out = np.maximum(total, shadow)
    save(np.concatenate([np.clip(rgb, 0, 1), a_out[..., None]], axis=-1), "CaseTitanDisc", size)


def ring_canvas(size):
    return size * SS


def stroke_ring(n, lo, hi, strokes, width):
    """White strokes on a ring: each a list of (angle in radians, height 0..1 across the ring)."""
    img = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(img)
    c = n / 2

    def point(p):
        ang, v = p
        rad = (lo + (hi - lo) * v) * c
        return c + math.cos(ang) * rad, c - math.sin(ang) * rad

    for stroke in strokes:
        pts = []
        for p, q in zip(stroke, stroke[1:]):
            steps = max(2, int(abs(q[0] - p[0]) * 90) + 2)
            for k in range(steps):
                t = k / (steps - 1)
                pts.append(point((p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t)))
        d.line(pts, fill=255, width=width, joint="curve")
        for end in (pts[0], pts[-1]):
            rr = width / 2
            d.ellipse((end[0] - rr, end[1] - rr, end[0] + rr, end[1] + rr), fill=255)
    return img


# Glyphs in their own box: u across (0..1), v up the ring (0..1).
GLYPHS = [
    [[(0.0, 0.0), (0.0, 1.0), (1.0, 1.0), (1.0, 0.0)], [(0.5, 0.0), (0.5, 0.62)]],
    [[(0.0, 0.5), (0.5, 1.0), (1.0, 0.5), (0.5, 0.0), (0.0, 0.5)], [(0.5, 0.36), (0.5, 0.64)]],
    [[(0.0, 1.0), (0.5, 0.35), (1.0, 1.0)], [(0.0, 0.0), (1.0, 0.0)]],
    [[(0.0, 0.0), (0.0, 1.0)], [(0.0, 1.0), (1.0, 0.55), (0.0, 0.3)], [(1.0, 0.55), (1.0, 0.0)]],
    [[(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.35, 1.0), (0.35, 0.42), (0.68, 0.42)]],
    [[(0.0, 0.0), (0.5, 0.65), (1.0, 0.0)], [(0.0, 1.0), (1.0, 1.0)]],
    [[(0.0, 1.0), (0.0, 0.35), (1.0, 0.35), (1.0, 1.0)], [(0.5, 0.35), (0.5, 0.0)]],
]


def runes(name, size, ring, count, seed, glyph_arc, pad=0.24):
    """A ring's engraving, white: runes round it and a slot through it at each side (0 and 180 degrees)."""
    n = size * SS
    lo, hi = RINGS[ring]
    # drawn to fill the texture: the ring's outer rim at the texture's edge
    scale = 1 / hi * 0.985
    lo, hi = lo * scale, hi * scale
    order = np.random.default_rng(seed).permutation(len(GLYPHS))
    strokes = []
    half = count // 2
    step = math.pi / (half + 1)
    k = 0
    for side in (0, 1):
        for i in range(half):
            middle = side * math.pi + step * (i + 1)
            glyph = GLYPHS[order[k % len(GLYPHS)]]
            k += 1
            for line in glyph:
                # reads from outside: u runs clockwise
                strokes.append([(middle + (0.5 - u) * glyph_arc, pad + (1 - 2 * pad) * v) for u, v in line])
    img = stroke_ring(n, lo, hi, strokes, max(3, int(n * 0.0098 * (1 if ring == 0 else 1.35))))
    d = ImageDraw.Draw(img)
    c = n / 2
    # the slots the light runs through
    half_height = 0.030 * scale * c * (1.0 if ring == 0 else 1.0)
    for sign in (-1, 1):
        x0, x1 = sorted((c + sign * lo * c * 1.012, c + sign * hi * c * 0.985))
        d.rectangle((x0, c - half_height, x1, c + half_height), fill=255)
        # and the marks beside them
        for side in (-1, 1):
            y = c + side * half_height * 2.3
            d.line((x0 + (x1 - x0) * 0.2, y, x0 + (x1 - x0) * 0.8, y), fill=255, width=max(2, int(half_height * 0.42)))
    mask = np.asarray(img).astype(np.float32) / 255
    rgba = np.concatenate([np.ones(mask.shape + (3,), np.float32), mask[..., None]], axis=-1)
    save(rgba, name, size)


def core_sign(size=128):
    """The core's sign, white: a slot, a diamond in a circle, rays to the rim."""
    n = size * SS
    img = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(img)
    c = n / 2
    w = int(n * 0.020)
    R = c * 0.80
    d.ellipse((c - R, c - R, c + R, c + R), outline=255, width=w)
    q = c * 0.565
    d.line([(c, c - q), (c + q, c), (c, c + q), (c - q, c), (c, c - q)], fill=255, width=w, joint="curve")
    r2 = c * 0.235
    d.ellipse((c - r2, c - r2, c + r2, c + r2), outline=255, width=w)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        d.line((c + math.cos(a) * c * 0.47, c + math.sin(a) * c * 0.47, c + math.cos(a) * R, c + math.sin(a) * R), fill=255, width=w)
    # the slot through the middle, broken by the inner circle
    h = c * 0.055
    for sign in (-1, 1):
        x0, x1 = sorted((c + sign * r2, c + sign * c * 0.985))
        d.rectangle((x0, c - h, x1, c + h), fill=255)
    for k in (1, 3):
        a = k * math.pi / 2
        x, y = c + math.cos(a) * c * 0.90, c + math.sin(a) * c * 0.90
        s = c * 0.05
        d.polygon([(x, y - s), (x + s, y), (x, y + s), (x - s, y)], fill=255)
    mask = np.asarray(img).astype(np.float32) / 255
    save(np.concatenate([np.ones(mask.shape + (3,), np.float32), mask[..., None]], axis=-1), "CaseTitanCore", size)


# --- Steel Iris: one blade, a 45 degree wedge ------------------------------------------------------------------
# Its tip sits BLADE_PAD units in from the texture's lower left corner, its own edge runs right from
# there and its far side up the diagonal; the texture is BLADE_SIZE units across (CaseExtras.lua
# places it by those two numbers).
BLADE_SIZE, BLADE_PAD = 136.0, 4.0


def iris_blade(size=256):
    n = size * SS
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    x = (xx + 0.5) / n * BLADE_SIZE - BLADE_PAD              # along its own edge, UI units
    y = (n - yy - 0.5) / n * BLADE_SIZE - BLADE_PAD          # up into the blade
    far = (x - y) * math.sqrt(0.5)                           # inside its far side
    soft = 0.5
    # it runs on a little under its neighbor, so no gap shows between them
    alpha = np.clip(0.5 + y / (2 * soft), 0, 1) * np.clip(0.5 + (far + 1.0) / (2 * soft), 0, 1)
    rng = np.random.default_rng(5)
    lines = np.interp(y, np.linspace(-6, 140, 3200), np.convolve(rng.normal(0, 1, 3200), np.ones(3) / 3, "same"))
    # brushed along its edge, lighter toward it
    lum = 0.335 + 0.020 * lines + 0.11 * np.exp(-np.clip(y, 0, 999) / 26) - 0.05 * smoothstep(0, 130, np.hypot(x, y))
    # the edge: a bright bevel, a dark line behind it
    lum += 0.52 * np.exp(-((y - 0.8) / 0.75) ** 2)
    lum -= 0.14 * np.exp(-((y - 2.9) / 0.8) ** 2)
    # the shadow of the neighbor that lies over it
    lum *= 1 - 0.64 * np.exp(-np.clip(far, 0, 999) / 5.5)
    rgb = np.clip(lum, 0, 1.2)[..., None] * np.array((0.86, 0.93, 1.0))
    # a gold inlay along the edge
    inlay = np.exp(-(((y - 7.4) / 0.72) ** 4)) * smoothstep(9, 15, far)
    gold = np.array((0.95, 0.72, 0.35)) * (0.74 + 0.24 * smoothstep(0, 90, x))[..., None]
    rgb = rgb * (1 - 0.88 * inlay[..., None]) + gold * 0.88 * inlay[..., None]
    save(np.concatenate([np.clip(rgb, 0, 1), alpha[..., None]], axis=-1), "CaseIrisBlade", size)


# --- Mosaic: the back of a tile, gilded -----------------------------------------------------------------------
def tile(size=64):
    n = size * SS * 2
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    x, y = (xx + 0.5) / n * 2 - 1, 1 - (yy + 0.5) / n * 2
    edge = 1 - np.maximum(np.abs(x), np.abs(y))
    # a raised plate: its four chamfers lit from above left
    top = (y >= np.abs(x)) * 1.0
    left = (-x > np.abs(y)) * 1.0
    right = (x > np.abs(y)) * 1.0
    low = (-y >= np.abs(x)) * 1.0
    rim = 1 - smoothstep(0.10, 0.13, edge)
    lum = 0.60 + 0.10 * y - 0.05 * x
    lum = lum * (1 - rim) + rim * (0.98 * top + 0.78 * left + 0.42 * right + 0.30 * low)
    # an engraved diamond and its frame
    diamond = np.abs(x) + np.abs(y)

    def groove(d, w):
        return np.exp(-(d / w) ** 2)
    lum -= 0.36 * groove(diamond - 0.56, 0.030)
    lum += 0.22 * groove(diamond - 0.62, 0.024) * (y < 0) + 0.16 * groove(diamond - 0.50, 0.024) * (y > 0)
    square = np.maximum(np.abs(x), np.abs(y))
    lum -= 0.24 * groove(square - 0.74, 0.020)
    # the diamond's facets
    inner = 1 - smoothstep(0.48, 0.52, diamond)
    facet = np.where(y > 0, np.where(x < 0, 0.95, 0.74), np.where(x < 0, 0.56, 0.42))
    lum = lum * (1 - 0.75 * inner) + facet * 0.75 * inner
    rng = np.random.default_rng(4)
    noise = np.asarray(Image.fromarray(rng.normal(0, 1, (n // 8, n // 8)).astype(np.float32), "F").resize((n, n), Image.Resampling.BICUBIC))
    lum = np.clip(lum + 0.018 * noise, 0, 1.1)[..., None]
    dark, mid, light = np.array((0.22, 0.14, 0.06)), np.array((0.74, 0.53, 0.24)), np.array((1.0, 0.90, 0.62))
    rgb = np.where(lum < 0.5, dark + (mid - dark) * lum / 0.5, mid + (light - mid) * (lum - 0.5) / 0.5)
    save(np.concatenate([np.clip(rgb, 0, 1), np.ones((n, n, 1), np.float32)], axis=-1), "CaseTile", size)


if __name__ == "__main__":
    titan_disc()
    runes("CaseTitanOuter", 256, 0, 14, 3, 0.215)
    runes("CaseTitanMiddle", 256, 1, 8, 8, 0.36)
    core_sign()
    iris_blade()
    tile()
