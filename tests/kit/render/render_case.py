"""Draws the opening styles without the game: the addon's own animation code (Case.lua, CaseStyles.lua,
CaseExtras.lua) runs against a model of the game's frames (render_mock.lua), and what it would draw
is drawn here: textures from Media, anchors, masks, clipping, blending, turned and skewed textures.

    python render_case.py titan                     a sheet of moments, out/titan.png
    python render_case.py titan,iris 0.2 0.4 0.6    those moments (seconds since it opened)
    python render_case.py all
    python render_case.py titan --video             a 60 fps loop, out/titan.mp4 (needs ffmpeg)

The slot's card and the loot icons are stand-ins drawn here (the game's own aren't in the addon).
Needs numpy, Pillow and lupa.
"""
import math
import os
import subprocess
import sys

import numpy as np
from lupa import LuaRuntime
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.abspath(os.environ.get("BGV_ROOT", os.path.join(HERE, "..", "..", "..")))
OUT = os.path.join(HERE, "out")
VIEW = (70, 330, 70, 230)   # UI units: left, right, bottom, top
SCALE = 3
CW, CH = (VIEW[1] - VIEW[0]) * SCALE, (VIEW[3] - VIEW[2]) * SCALE
SLOT = (90.5, 309.5, 87, 213)       # the slot in UI units (left, right, bottom, top)
MARGIN = 6
WIDTH = 520                         # a picture of the slot, in pixels
LEAVE = 2.2                         # when the pointer leaves

cache = {}


# --- stand-ins: the slot's card (dark slate, a bronze frame, cut corners) and loot icons ---------------------
def face_card():
    k = 4
    w, h = 219 * k, 126 * k
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    cut = 9 * k

    def chamfer(inset, c):
        return [(inset + c, inset), (w - 1 - inset - c, inset), (w - 1 - inset, inset + c), (w - 1 - inset, h - 1 - inset - c),
                (w - 1 - inset - c, h - 1 - inset), (inset + c, h - 1 - inset), (inset, h - 1 - inset - c), (inset, inset + c)]

    d = ImageDraw.Draw(img)
    d.polygon(chamfer(0, cut), fill=(14, 12, 11, 255))                       # the outer dark edge
    d.polygon(chamfer(1.2 * k, cut - 0.5 * k), fill=(158, 122, 70, 255))     # the bronze frame
    d.polygon(chamfer(2.6 * k, cut - 1.1 * k), fill=(20, 18, 18, 255))       # its inner dark line
    # the slate: lighter toward the top, a faint warm light in the middle
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    top, bottom = np.array((44, 41, 40)), np.array((24, 22, 23))
    t = (yy / h)[..., None]
    rgb = top * (1 - t) + bottom * t
    glow = np.clip(1 - np.hypot((xx - w / 2) / (w * 0.55), (yy - h * 0.45) / (h * 0.6)), 0, 1) ** 2 * 0.25
    rgb = rgb * (1 - glow[..., None]) + np.array((92, 78, 60)) * glow[..., None]
    rng = np.random.default_rng(3)
    rgb += rng.normal(0, 2.2, rgb.shape[:2])[..., None]                      # a little grain
    slate = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).polygon(chamfer(3.4 * k, cut - 1.5 * k), fill=255)
    img.paste(slate, (0, 0), mask)
    # a highlight along the frame's top edge
    hl = Image.new("L", (w, h), 0)
    ImageDraw.Draw(hl).line([(1.2 * k + cut, 1.6 * k), (w - 1.2 * k - cut, 1.6 * k)], fill=170, width=int(0.7 * k))
    img.alpha_composite(Image.merge("RGBA", (Image.new("L", (w, h), 236), Image.new("L", (w, h), 204), Image.new("L", (w, h), 140), hl)))
    return np.asarray(img).astype(np.float32) / 255


ICON_COLORS = [(120, 64, 168), (40, 98, 168), (168, 92, 34), (60, 120, 70), (140, 44, 52), (46, 120, 140),
               (110, 86, 40), (88, 60, 140), (34, 70, 120), (150, 70, 110), (70, 110, 40), (120, 100, 70)]


def glyph(index, s):
    """A light silhouette of a piece of gear, drawn on an s x s mask."""
    m = Image.new("L", (s, s), 0)
    d = ImageDraw.Draw(m)
    c = s / 2
    kind = index % 12
    if kind == 0:      # sword
        d.polygon([(c - 0.06 * s, 0.62 * s), (c + 0.06 * s, 0.62 * s), (c + 0.04 * s, 0.14 * s), (c, 0.08 * s), (c - 0.04 * s, 0.14 * s)], fill=255)
        d.rectangle((c - 0.2 * s, 0.62 * s, c + 0.2 * s, 0.68 * s), fill=255)
        d.rectangle((c - 0.035 * s, 0.68 * s, c + 0.035 * s, 0.86 * s), fill=255)
        d.ellipse((c - 0.06 * s, 0.85 * s, c + 0.06 * s, 0.95 * s), fill=255)
    elif kind == 1:    # shield
        d.polygon([(0.22 * s, 0.18 * s), (0.78 * s, 0.18 * s), (0.76 * s, 0.55 * s), (c, 0.88 * s), (0.24 * s, 0.55 * s)], fill=255)
    elif kind == 2:    # helm
        d.chord((0.2 * s, 0.16 * s, 0.8 * s, 0.86 * s), 180, 360, fill=255)
        d.rectangle((0.2 * s, 0.5 * s, 0.8 * s, 0.78 * s), fill=255)
        d.rectangle((0.3 * s, 0.5 * s, 0.7 * s, 0.58 * s), fill=0)
    elif kind == 3:    # ring
        d.ellipse((0.22 * s, 0.32 * s, 0.78 * s, 0.88 * s), fill=255)
        d.ellipse((0.32 * s, 0.42 * s, 0.68 * s, 0.78 * s), fill=0)
        d.polygon([(c, 0.12 * s), (c + 0.12 * s, 0.26 * s), (c, 0.38 * s), (c - 0.12 * s, 0.26 * s)], fill=255)
    elif kind == 4:    # boots
        d.polygon([(0.34 * s, 0.14 * s), (0.58 * s, 0.14 * s), (0.58 * s, 0.6 * s), (0.82 * s, 0.7 * s), (0.82 * s, 0.86 * s), (0.3 * s, 0.86 * s)], fill=255)
    elif kind == 5:    # cloak
        d.polygon([(0.36 * s, 0.14 * s), (0.64 * s, 0.14 * s), (0.86 * s, 0.88 * s), (c, 0.8 * s), (0.14 * s, 0.88 * s)], fill=255)
    elif kind == 6:    # axe
        d.rectangle((c - 0.03 * s, 0.12 * s, c + 0.03 * s, 0.9 * s), fill=255)
        d.chord((0.18 * s, 0.14 * s, 0.62 * s, 0.56 * s), 90, 270, fill=255)
        d.chord((0.38 * s, 0.14 * s, 0.82 * s, 0.56 * s), 270, 90, fill=255)
    elif kind == 7:    # staff
        d.rectangle((c - 0.03 * s, 0.3 * s, c + 0.03 * s, 0.92 * s), fill=255)
        d.ellipse((c - 0.13 * s, 0.1 * s, c + 0.13 * s, 0.36 * s), fill=255)
    elif kind == 8:    # gloves
        d.rounded_rectangle((0.28 * s, 0.32 * s, 0.72 * s, 0.86 * s), radius=0.08 * s, fill=255)
        for i in range(4):
            x = 0.3 * s + i * 0.105 * s
            d.rounded_rectangle((x, 0.14 * s, x + 0.085 * s, 0.4 * s), radius=0.04 * s, fill=255)
    elif kind == 9:    # chest
        d.polygon([(0.26 * s, 0.18 * s), (0.4 * s, 0.14 * s), (c, 0.24 * s), (0.6 * s, 0.14 * s), (0.74 * s, 0.18 * s),
                   (0.84 * s, 0.4 * s), (0.72 * s, 0.46 * s), (0.7 * s, 0.86 * s), (0.3 * s, 0.86 * s), (0.28 * s, 0.46 * s), (0.16 * s, 0.4 * s)], fill=255)
    elif kind == 10:   # trinket: a cut stone
        d.polygon([(c, 0.12 * s), (0.82 * s, 0.4 * s), (0.7 * s, 0.84 * s), (0.3 * s, 0.84 * s), (0.18 * s, 0.4 * s)], fill=255)
    else:              # bow
        d.arc((0.18 * s, 0.1 * s, 0.82 * s, 0.9 * s), 100, 260, fill=255, width=int(0.07 * s))
        d.line([(0.42 * s, 0.13 * s), (0.42 * s, 0.87 * s)], fill=255, width=int(0.02 * s))
    return m


def icon(index):
    s = 256
    base = np.array(ICON_COLORS[index % len(ICON_COLORS)], np.float32)
    yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
    light = np.clip(1.25 - np.hypot(xx - s * 0.35, yy - s * 0.3) / (s * 0.9), 0.35, 1.25)
    rgb = np.clip(base[None, None, :] * light[..., None], 0, 255)
    img = Image.fromarray(rgb.astype(np.uint8), "RGB").convert("RGBA")
    g = glyph(index, s).filter(ImageFilter.GaussianBlur(1.2))
    shadow = g.filter(ImageFilter.GaussianBlur(6))
    img.alpha_composite(Image.merge("RGBA", (Image.new("L", (s, s), 0),) * 3 + (shadow.point(lambda v: v * 150 // 255),)), (6, 8))
    shade = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    gy = np.clip(255 - yy * 0.55, 0, 255).astype(np.uint8)
    metal = Image.merge("RGBA", (Image.fromarray(np.clip(gy.astype(np.int32) + 0, 0, 255).astype(np.uint8)),
                                 Image.fromarray(np.clip(gy.astype(np.int32) - 18, 0, 255).astype(np.uint8)),
                                 Image.fromarray(np.clip(gy.astype(np.int32) - 60, 0, 255).astype(np.uint8)), g))
    img.alpha_composite(metal)
    d = ImageDraw.Draw(img)
    d.rectangle((0, 0, s - 1, s - 1), outline=(10, 10, 10, 255), width=10)
    d.rectangle((10, 10, s - 11, s - 11), outline=(255, 255, 255, 40), width=3)
    return np.asarray(img).astype(np.float32) / 255


def load(item):
    key = "card" if item.get("atlas") or item.get("file") == "FACE" else item.get("file")
    if key in cache:
        return cache[key]
    if key == "card":
        arr = face_card()
    elif isinstance(key, (int, float)):
        arr = icon(int(key) - 5001)
    else:
        name = str(key).split("\\")[-1]
        path = os.path.join(ADDON, "Media", name + ".tga")
        if os.path.exists(path):
            arr = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32) / 255
        elif "WHITE8X8" in name:
            arr = np.ones((8, 8, 4), np.float32)
        elif "TempPortraitAlphaMask" in name:
            yy, xx = np.mgrid[0:128, 0:128]
            arr = np.ones((128, 128, 4), np.float32)
            arr[..., 3] = np.clip((1 - np.hypot(xx + 0.5 - 64, yy + 0.5 - 64) / 64) * 40, 0, 1)
        else:
            arr = np.full((16, 16, 4), 0.5, np.float32)
    cache[key] = arr
    return arr


def sample(arr, u, v, wrap):
    h, w = arr.shape[:2]
    if wrap:
        u, v = u % 1.0, v % 1.0
        inside = np.ones(u.shape, bool)
    else:
        inside = (u >= 0) & (u <= 1) & (v >= 0) & (v <= 1)
        u, v = np.clip(u, 0, 1), np.clip(v, 0, 1)
    x = np.clip(u * w - 0.5, 0, w - 1)
    y = np.clip(v * h - 0.5, 0, h - 1)
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    x1, y1 = np.minimum(x0 + 1, w - 1), np.minimum(y0 + 1, h - 1)
    fx, fy = (x - x0)[..., None], (y - y0)[..., None]
    out = (arr[y0, x0] * (1 - fx) * (1 - fy) + arr[y0, x1] * fx * (1 - fy)
           + arr[y1, x0] * (1 - fx) * fy + arr[y1, x1] * fx * fy)
    out[~inside] = 0
    return out


def to_px(x, y):
    return (x - VIEW[0]) * SCALE, (VIEW[3] - y) * SCALE


def texture_at(item, s, tt):
    """The texture's place (u, v) under a pixel at (s, tt) of its rectangle."""
    coords = item["coords"]
    if coords and len(coords) == 8:
        ulx, uly, llx, lly, urx, ury, lrx, lry = coords
        return ulx + s * (urx - ulx) + tt * (llx - ulx), uly + s * (ury - uly) + tt * (lly - uly)
    if coords and len(coords) == 4:
        left, right, top, bottom = coords
        return left + s * (right - left), top + tt * (bottom - top)
    return s, tt


def shade(canvas, item, box, ux, uy, u, v, cover, wrap):
    ix0, iy0, ix1, iy1 = box
    if item.get("solid"):
        src = np.empty(u.shape + (4,), np.float32)
        src[...] = tuple(item["solid"])
    else:
        src = sample(load(item), u, v, wrap)
    grey = float(item.get("grey") or 0)
    if grey > 0:
        light = (src[..., :3] @ np.array((0.299, 0.587, 0.114), np.float32))[..., None]
        src[..., :3] = src[..., :3] * (1 - grey) + light * grey
    color = item["color"]
    if item.get("gradient"):
        blend = item["gradient"]
        l, r, b, t = item["rect"]
        way = (uy - b) / (t - b) if blend["up"] else (ux - l) / (r - l)
        color = [blend["from"][k] + (blend["to"][k] - blend["from"][k]) * way for k in range(4)]
    src[..., 0] *= color[0]
    src[..., 1] *= color[1]
    src[..., 2] *= color[2]
    alpha = src[..., 3] * color[3] * item["alpha"] * cover
    for m in item["masks"]:
        ml, mr, mb, mt = m["rect"]
        mu = (ux - ml) / (mr - ml)
        mv = (mt - uy) / (mt - mb)
        ma = sample(load({"file": m["file"]}), mu, mv, False)[..., 3]
        if m.get("wrap") == "CLAMPTOWHITE":
            # outside the mask: opaque white, so what it masks shows there
            ma = np.where((mu < 0) | (mu > 1) | (mv < 0) | (mv > 1), 1.0, ma)
        alpha = alpha * ma
    region = canvas[iy0:iy1, ix0:ix1]
    rgb = src[..., :3]
    if item["blend"] == "ADD":
        region[..., :3] = np.minimum(1, region[..., :3] + rgb * alpha[..., None])
    else:
        region[..., :3] = region[..., :3] * (1 - alpha[..., None]) + rgb * alpha[..., None]


def pixels(l2, r2, b2, t2):
    # the pixels whose middle is inside, as a graphics card fills them, so textures side by side never share one;
    # at least one, for a fine line
    px0, py0 = to_px(l2, t2)
    px1, py1 = to_px(r2, b2)
    ix0, iy0 = int(math.ceil(px0 - 0.5)), int(math.ceil(py0 - 0.5))
    ix1, iy1 = max(ix0 + 1, int(math.ceil(px1 - 0.5))), max(iy0 + 1, int(math.ceil(py1 - 0.5)))
    ix0, iy0, ix1, iy1 = max(0, ix0), max(0, iy0), min(CW, ix1), min(CH, iy1)
    if ix1 <= ix0 or iy1 <= iy0:
        return None
    ys, xs = np.mgrid[iy0:iy1, ix0:ix1].astype(np.float32)
    return (ix0, iy0, ix1, iy1), (xs + 0.5) / SCALE + VIEW[0], VIEW[3] - (ys + 0.5) / SCALE


def draw_corners(canvas, item):
    """A texture whose corners were moved: two flat triangles, as the game draws it."""
    l, r, b, t = item["rect"]
    cl, cr, cb, ct = item["clip"]
    ul, ll, ur, lr = item["corners"]
    points = [(l + ul[0], t + ul[1], 0, 0), (l + ll[0], b + ll[1], 0, 1), (r + ur[0], t + ur[1], 1, 0), (r + lr[0], b + lr[1], 1, 1)]
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    l2, r2 = max(min(xs), cl, VIEW[0]), min(max(xs), cr, VIEW[1])
    b2, t2 = max(min(ys), cb, VIEW[2]), min(max(ys), ct, VIEW[3])
    if r2 <= l2 or t2 <= b2:
        return
    found = pixels(l2, r2, b2, t2)
    if not found:
        return
    box, ux, uy = found
    done = np.zeros(ux.shape, bool)
    s, tt = np.zeros_like(ux), np.zeros_like(ux)
    for a, bb, c in ((0, 1, 2), (3, 2, 1)):
        (ax, ay, au, av), (bx, by, bu, bv), (cx, cy, cu, cv) = points[a], points[bb], points[c]
        area = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay)
        if abs(area) < 1e-6:
            continue
        w1 = ((bx - ux) * (cy - uy) - (cx - ux) * (by - uy)) / area
        w2 = ((cx - ux) * (ay - uy) - (ax - ux) * (cy - uy)) / area
        w3 = 1 - w1 - w2
        inside = (w1 >= -1e-4) & (w2 >= -1e-4) & (w3 >= -1e-4) & ~done
        s = np.where(inside, w1 * au + w2 * bu + w3 * cu, s)
        tt = np.where(inside, w1 * av + w2 * bv + w3 * cv, tt)
        done |= inside
    inside = done & (ux >= cl) & (ux <= cr) & (uy >= cb) & (uy <= ct)
    u, v = texture_at(item, s, tt)
    shade(canvas, item, box, ux, uy, u, v, inside.astype(np.float32), False)


def draw(canvas, item):
    if item.get("corners"):
        return draw_corners(canvas, item)
    l, r, b, t = item["rect"]
    cl, cr, cb, ct = item["clip"]
    l2, r2, b2, t2 = max(l, cl, VIEW[0]), min(r, cr, VIEW[1]), max(b, cb, VIEW[2]), min(t, ct, VIEW[3])
    if r2 <= l2 or t2 <= b2:
        return
    found = pixels(l2, r2, b2, t2)
    if not found:
        return
    box, ux, uy = found
    s = (ux - l) / (r - l)
    tt = (t - uy) / (t - b)
    rot = item["rotation"]
    if rot:
        # the texture turns counterclockwise about its centre: sample the turned-back point
        cx, cy = s - 0.5, -(tt - 0.5)
        ca, sa = math.cos(-rot), math.sin(-rot)
        s, tt = cx * ca - cy * sa + 0.5, 0.5 - (cx * sa + cy * ca)
    coords = item["coords"]
    wrap = not rot and coords is not None and len(coords) == 4 and (min(coords) < 0 or max(coords) > 1)
    u, v = texture_at(item, s, tt)
    shade(canvas, item, box, ux, uy, u, v, 1.0, wrap)


def lua_to_py(obj):
    if hasattr(obj, "items"):
        keys = list(obj.keys())
        if keys and all(isinstance(k, int) for k in keys):
            return [lua_to_py(obj[k]) for k in sorted(keys)]
        return {k: lua_to_py(v) for k, v in obj.items()}
    return obj


def picture(shot):
    """The slot, and a little round it, WIDTH across."""
    canvas = np.zeros((CH, CW, 3), np.float32)
    canvas[...] = np.array((22, 20, 19), np.float32) / 255
    for item in shot["list"]:
        item.setdefault("coords", None)
        item.setdefault("masks", [])
        item.setdefault("solid", None)
        draw(canvas, item)
    img = Image.fromarray((np.clip(canvas, 0, 1) * 255).astype(np.uint8))
    x0, y0 = to_px(SLOT[0] - MARGIN, SLOT[3] + MARGIN)
    x1, y1 = to_px(SLOT[1] + MARGIN, SLOT[2] - MARGIN)
    img = img.crop((int(x0), int(y0), int(x1), int(y1)))
    height = int(round(WIDTH * img.height / img.width))
    return img.resize((WIDTH - WIDTH % 2, height - height % 2), Image.Resampling.LANCZOS)


def sheet(style, shots, cols=3):
    pictures = []
    for shot in shots:
        img = picture(shot)
        ImageDraw.Draw(img).text((5, 3), shot["phase"], fill=(160, 160, 160))
        pictures.append(img)
    w, h = pictures[0].size
    rows = (len(pictures) + cols - 1) // cols
    img = Image.new("RGB", (cols * (w + 8) - 8, rows * (h + 8) - 8), (8, 8, 9))
    for index, one in enumerate(pictures):
        img.paste(one, ((index % cols) * (w + 8), (index // cols) * (h + 8)))
    path = os.path.join(OUT, style + ".png")
    img.save(path)
    return path


def video(style, shots, fps):
    path = os.path.join(OUT, style + ".mp4")
    w, h = picture(shots[0]).size
    pipe = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (w, h),
                             "-r", str(fps), "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", "17", "-pix_fmt", "yuv420p",
                             "-movflags", "+faststart", path], stdin=subprocess.PIPE)
    # shut for a moment before and after, so the loop has a rest in it
    shots = [shots[0]] * (fps * 2 // 5) + shots + [shots[-1]] * (fps * 2 // 5)
    last, data = None, None
    for shot in shots:
        if shot is not last:
            last, data = shot, picture(shot).tobytes()
        pipe.stdin.write(data)
    pipe.stdin.close()
    pipe.wait()
    return path


def main():
    args = [a for a in sys.argv[1:] if a != "--video"]
    moving = "--video" in sys.argv
    os.makedirs(OUT, exist_ok=True)
    os.chdir(ADDON)
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(open(os.path.join(HERE, "render_mock.lua"), encoding="utf-8").read())
    which = args[0] if args else "all"
    if moving:
        times = [index / 60 for index in range(int((LEAVE + 0.95) * 60))]
    else:
        times = [float(x) for x in args[1:]] or [0.08, 0.2, 0.32, 0.45, 0.6, 0.75, 0.9, 1.1, 1.6, 2.3, 2.45, 2.6]
    for style in (list(lua_to_py(lua.globals().Styles())) if which == "all" else which.split(",")):
        shots = lua_to_py(lua.globals().Film(style, lua.table(*times), LEAVE))
        print("wrote", video(style, shots, 60) if moving else sheet(style, shots))


if __name__ == "__main__":
    main()
