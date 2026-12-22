"""Draws the addon's windows without the game: the whole addon runs in whole.lua's game with real geometry
(geometry.lua), and what it would show is drawn to a picture. The textures are the addon's own; the game's
art is a stand-in drawn here, or taken from pictures of it in a folder of yours (--art DIR: locked.png and
unlocked.png, a slot's card; vault657.png and vault737.png, the window without its slots, that high).

    python render_ui.py vault                     the vault window, out/ui_vault.png
    python render_ui.py popup,table,settings      several, each to its own picture
    python render_ui.py vault --lang deDE         in another language (BetterGreatVaultCharDB.language)
    python render_ui.py vault --skin gw2          as another addon leaves the vault (skins.lua)

Text is measured with a font like the game's, stretched to its widths (from screenshots): close, not exact.
Needs numpy, Pillow and lupa.
"""
import argparse
import os
import re
import sys

import numpy as np
from lupa.lua51 import LuaRuntime
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
KIT = os.path.dirname(HERE)
sys.path[:0] = [HERE, KIT]
import render_case as rc  # noqa: E402
import whole_test  # noqa: E402

OUT = os.path.join(HERE, "out")
SS = 4  # text is drawn this much larger, then shrunk
FONTS = [r"C:\Windows\Fonts\georgia.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf"]
CJK = [r"C:\Windows\Fonts\malgun.ttf", r"C:\Windows\Fonts\msyh.ttc", "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc"]
SCREEN = (1920, 1080)


def first(paths):
    return next((path for path in paths if os.path.exists(path)), None)


ROMAN, ASIAN = first(FONTS), first(CJK)
CODES = re.compile(r"\|c([0-9a-fA-F]{8})|\|cn[^:]*:|\|r|\|H.*?\|h|\|h|\|[TA]([^|]*)\|[ta]")
fonts, widths, art = {}, {}, {}


def asian(text):
    return any(ord(c) > 0x2E7F for c in text)


def font_for(text, px):
    key = (asian(text), round(px * 4))
    if key not in fonts:
        path = ASIAN if key[0] else ROMAN
        fonts[key] = ImageFont.truetype(path, max(1, px)) if path else ImageFont.load_default(max(1, px))
    return fonts[key]


def stretch(text, size):
    """How much wider the game's letters are than the stand-in's (measured on screenshots)."""
    return 1.0 if asian(text) else 1.2 if size <= 11 else 1.14


def text_width(text, size):
    key = (text, round(size * 10))
    if key not in widths:
        widths[key] = font_for(text, size * 8).getlength(text) / 8 * stretch(text, size)
    return widths[key]


# --- stand-ins for the game's art -----------------------------------------------------------------------------
def locked_card():
    card = rc.face_card().astype(np.float32)
    grey = card[..., :3] @ np.array([0.35, 0.45, 0.2], np.float32)
    out = card.copy()
    for k, tone in enumerate((1.0, 1.02, 1.03)):
        out[..., k] = np.clip(np.minimum(grey * 1.18 + 0.075, 0.47 + 0.12 * grey) * tone, 0, 1)
    img = Image.fromarray((out * 255).astype(np.uint8), "RGBA")
    d = ImageDraw.Draw(img)
    k = img.width / 219
    x, y = 67.2 * k, 78.9 * k
    for sx, sy in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
        d.line((x, y, x + sx * 27 * k, y + sy * 27 * k), fill=(40, 38, 36, 255), width=int(9 * k))
    for radius, shade in ((25, 74), (19, 22), (17, 100)):
        r, c = radius * k, radius * k * 0.41
        d.polygon([(x - c, y - r), (x + c, y - r), (x + r, y - c), (x + r, y + c), (x + c, y + r), (x - c, y + r), (x - r, y + c), (x - r, y - c)],
                  fill=(shade, shade, shade - 4, 255))
    d.ellipse((x - 5 * k, y - 9 * k, x + 5 * k, y + 1 * k), fill=(8, 8, 8, 255))
    d.rectangle((x - 2.6 * k, y, x + 2.6 * k, y + 9 * k), fill=(8, 8, 8, 255))
    return np.asarray(img).astype(np.float32) / 255


def window_art():
    """The vault's window: dark, with a plain bronze frame."""
    w, h = 1165, 737
    yy = np.linspace(0, 1, h)[:, None, None]
    img = Image.fromarray(np.clip(np.array((32, 28, 25)) * (1 - 0.4 * yy) * np.ones((h, w, 3)), 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    d = ImageDraw.Draw(img)
    d.rectangle((0, 0, w - 1, h - 1), outline=(70, 64, 58, 255), width=9)
    d.rectangle((10, 10, w - 11, h - 11), outline=(130, 96, 50, 255), width=2)
    d.ellipse((w / 2 - 45, -30, w / 2 + 45, 60), fill=(120, 116, 104, 255))
    return np.asarray(img).astype(np.float32) / 255


def flat_art():
    """The vault's window as most skins leave it: a plain dark panel, in front of nothing."""
    img = np.zeros((657, 1165, 4), np.float32)
    img[..., :3], img[..., 3] = np.array((0.055, 0.058, 0.065)), 0.96
    img[8:10, 10:-10], img[-10:-8, 10:-10], img[8:-8, 10:12], img[8:-8, -12:-10] = ((0.16, 0.16, 0.17, 1),) * 4
    return img


def tile_art():
    """EllesmereUI's card: a picture whose upper half is for a locked slot, the lower one for a complete one."""
    yy, xx = np.mgrid[0:256, 0:256].astype(np.float32)
    weave = 0.012 * np.sin(xx / 5) * np.sin(yy / 5) - 0.02 * ((yy % 128) / 128)
    img = np.ones((256, 256, 4), np.float32)
    img[..., :3] = np.array((0.17, 0.2, 0.225))
    img[128:, :, :3] = np.array((0.2, 0.27, 0.25))
    img[..., :3] += weave[..., None]
    return img


def padlock():
    """A small lock, where a skin shows a picture of its own."""
    img = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.arc((36, 10, 92, 80), 180, 360, fill=(190, 184, 170, 255), width=12)
    d.line((42, 45, 42, 66), fill=(190, 184, 170, 255), width=12)
    d.line((86, 45, 86, 66), fill=(190, 184, 170, 255), width=12)
    d.rounded_rectangle((26, 58, 102, 116), 8, fill=(170, 150, 104, 255))
    d.ellipse((57, 76, 71, 90), fill=(40, 34, 26, 255))
    return np.asarray(img).astype(np.float32) / 255


def put_art_behind(game):
    """The window's own art, for picture(behind=True)."""
    if ARGS.skin in ("gw2", "ellesmere", "elvui"):
        rc.cache["behind"] = flat_art()
    else:
        rc.cache["behind"] = picture_file("vault%d.png" % round(game.lua.eval("WeeklyRewardsFrame:GetHeight()")), window_art)


plain_load = rc.load


def load(item):
    atlas = item.get("atlas") or (str(item.get("file"))[6:] if str(item.get("file")).startswith("atlas:") else None)
    if not atlas:
        if "lock" in str(item.get("file")).lower().rsplit("\\", 1)[-1].rsplit("/", 1)[-1] and "Vault" not in str(item.get("file")):
            return art.setdefault("padlock", padlock())
        return plain_load(item)
    if atlas not in art:
        if atlas.endswith("reward-locked"):
            art[atlas] = cut(picture_file("locked.png", locked_card))
        elif atlas.endswith("reward-unlocked"):
            art[atlas] = cut(picture_file("unlocked.png", rc.face_card))
        elif atlas == "characterupdate_background":
            art[atlas] = tile_art()
        else:
            art[atlas] = np.zeros((4, 4, 4), np.float32)  # not drawn: Blizzard's glows and ticks
    return art[atlas]


def picture_file(name, otherwise):
    path = os.path.join(ARGS.art or "", name)
    if ARGS.art and os.path.exists(path):
        return np.array(Image.open(path).convert("RGBA")).astype(np.float32) / 255
    return otherwise()


def cut(card):
    """A slot's card without what isn't part of it: a picture of one has the window behind it in the card's cut
    corners, where whatever sticks out from under the card has to show. (Its frame runs 2.2 inside the slot, the
    corners cut by 10.5.)"""
    h, w = card.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    x, y = abs((xx + 0.5) / w * 219 - 109.5), abs((yy + 0.5) / h * 126 - 63)
    out = np.maximum(np.maximum(x - 107.3, y - 60.6), (x + y - 107.3 - 60.6 + 10.5) / np.sqrt(2)) - 1.2
    card = card.copy()
    card[..., 3] *= np.clip(0.5 - out / 0.6, 0, 1)
    return card


rc.load = load


# --- text -----------------------------------------------------------------------------------------------------
def runs(line, color):
    """A line's pieces with their colors: (text, color)."""
    out, at, now = [], 0, color
    for m in CODES.finditer(line):
        if m.start() > at:
            out.append((line[at:m.start()], now))
        at = m.end()
        if m.group(1):
            value = m.group(1)
            now = tuple(int(value[i:i + 2], 16) / 255 for i in (2, 4, 6)) + (color[3],)
        elif m.group(0) == "|r":
            now = color
        elif m.group(2) is not None:
            out.append((None, float((m.group(2).split(":") + ["12"])[1] or 12)))
    if at < len(line):
        out.append((line[at:], now))
    return out


def draw_text(canvas, item, scale):
    l, r, b, t = item["rect"]
    cl, cr, cb, ct = item["clip"]
    size, lines = item["size"], item["lines"]
    unit = item["scale"]
    height = len(lines) * item["leading"]
    top = {"TOP": t, "BOTTOM": b + height}.get(item["justifyV"], (t + b) / 2 + height / 2)
    for index, line in enumerate(lines):
        pieces = runs(line, tuple(item["color"]))
        width = sum(text_width(p, size) if p is not None else c * unit for p, c in pieces)
        x = {"LEFT": l, "RIGHT": r - width}.get(item["justify"], (l + r) / 2 - width / 2)
        y = top - index * item["leading"]
        for text, color in pieces:
            if text is None:
                x += color * unit
                continue
            w = text_width(text, size)
            stamp(canvas, text, color, x, y, w, item, scale, (max(cl, rc.VIEW[0]), min(cr, rc.VIEW[1]), max(cb, rc.VIEW[2]), min(ct, rc.VIEW[3])))
            x += w


def stamp(canvas, text, color, x, y, width, item, scale, clip):
    size = item["size"]
    font = font_for(text, size * scale * SS)
    natural = max(1, int(np.ceil(font.getlength(text))) + 2)
    tall = int(size * scale * SS * 1.5)
    mask = Image.new("L", (natural, tall), 0)
    ImageDraw.Draw(mask).text((0, 0), text, fill=255, font=font)
    w, h = max(1, int(round(width * scale))), max(1, tall // SS)
    glyphs = np.asarray(mask.resize((w, h), Image.Resampling.LANCZOS)).astype(np.float32) / 255
    px, py = rc.to_px(x, y - (item["leading"] - size * 1.18) / 2)
    px, py = int(round(px)), int(round(py))
    edge = [(dx, dy, 0.9) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy] if item["outline"] else [(1, 1, 0.8)]
    for dx, dy, strength in edge:
        paste(canvas, glyphs * strength, (0, 0, 0), px + dx, py + dy, item["alpha"] * color[3], clip)
    paste(canvas, glyphs, color, px, py, item["alpha"] * color[3], clip)


def paste(canvas, mask, color, px, py, alpha, clip):
    x0, y1 = rc.to_px(clip[0], clip[2])
    x1, y0 = rc.to_px(clip[1], clip[3])
    left, top = max(px, int(x0), 0), max(py, int(y0), 0)
    right, bottom = min(px + mask.shape[1], int(np.ceil(x1)), rc.CW), min(py + mask.shape[0], int(np.ceil(y1)), rc.CH)
    if right <= left or bottom <= top:
        return
    a = (mask[top - py:bottom - py, left - px:right - px] * alpha)[..., None]
    region = canvas[top:bottom, left:right]
    region[...] = region * (1 - a) + np.array(color[:3], np.float32) * a


# --- pictures ---------------------------------------------------------------------------------------------------
def view(rect, pad, scale):
    l, r, b, t = rect
    rc.VIEW = (l - pad, r + pad, b - pad, t + pad)
    rc.SCALE = scale
    rc.CW, rc.CH = int(round((r - l + 2 * pad) * scale)), int(round((t - b + 2 * pad) * scale))


def picture(game, root, scale=1.2, pad=12, rect=None, behind=None):
    """`root` (a Lua expression) as it looks now."""
    lua = game.lua
    frame = lua.eval(root)
    rect = rect or tuple(lua.globals().W.Rect(frame))
    view(rect, pad, scale)
    canvas = np.zeros((rc.CH, rc.CW, 3), np.float32)
    canvas[...] = np.array((22, 20, 19), np.float32) / 255
    if behind is not None:
        place = tuple(lua.globals().W.Rect(frame))
        rc.draw(canvas, {"file": "behind", "atlas": None, "rect": place, "clip": (0, SCREEN[0], 0, SCREEN[1]), "color": (1, 1, 1, 1), "alpha": 1,
                         "blend": "BLEND", "rotation": 0, "coords": None, "masks": []})
    for item in rc.lua_to_py(lua.globals().W.Snapshot(frame)):
        for name in ("rect", "clip", "color"):
            item[name] = tuple(item[name])
        if "lines" in item:
            draw_text(canvas, item, scale)
            continue
        for name in ("coords", "solid", "corners", "file", "atlas"):
            item.setdefault(name, None)
        item["masks"] = item.get("masks") or []
        if isinstance(item["masks"], dict):
            item["masks"] = list(item["masks"].values())
        rc.draw(canvas, item)
    return Image.fromarray((np.clip(canvas, 0, 1) * 255).astype(np.uint8))


class Game:
    """The addon, logged in."""

    def __init__(self, language=None, skin=None, setup=""):
        self.lua = lua = whole_test.game()
        lua.globals().TextWidth = text_width
        lua.execute(whole_test.read(os.path.join(HERE, "geometry.lua")))
        lua.execute("BetterGreatVaultCharDB = { language = %s }" % ("'%s'" % language if language else "nil"))
        lua.execute(setup)
        if skin:
            lua.execute(whole_test.read(os.path.join(KIT, "skins.lua")))
            lua.execute("W.skin = '%s'" % skin)
        lua.eval("W.Load")(whole_test.toc_files())
        lua.execute("W.Login() EJModel.Run(6) W.PlaceVault()")
        if skin:
            lua.execute("W.Skin(W.skin)")

    def do(self, code):
        self.lua.execute(code)
        return self

    def run(self, seconds):
        self.lua.globals().EJModel.Run(seconds)
        return self

    def check(self):
        found = whole_test.errors(self.lua)
        for text, (count, trace) in found.items():
            print("ERROR %dx %s\n%s" % (count, text, trace))
        for caught in self.lua.eval("W.BGV.errors or {}").values():
            print("CAUGHT %dx %s" % (caught["count"], caught["message"]))


def vault_picture(game, **how):
    """The vault window, on its art."""
    put_art_behind(game)
    return picture(game, "WeeklyRewardsFrame", behind=True, **how)


SCENES = {}


def scene(fn):
    SCENES[fn.__name__] = fn
    return fn


@scene
def vault(game):
    game.do("WeeklyRewards_Show()").run(2)
    return vault_picture(game)


@scene
def reward(game):
    game.do("W.TurnWeek() W.PlaceVault() W.RollRewards(true) WeeklyRewards_Show()").run(6)
    return vault_picture(game)


@scene
def rewardclose(game):
    """Reward day close up: a reward's case, one selected, and an empty slot beside them."""
    game.do("W.TurnWeek() W.RollRewards(true) EJModel.Fire('WEEKLY_REWARDS_UPDATE')").run(3)
    game.do("W.PlaceVault() WeeklyRewards_Show()").run(6)
    game.do("WeeklyRewardsFrame:SelectActivity(WeeklyRewardsFrame:GetActivityFrame(3, 1))").run(1)
    put_art_behind(game)
    rows = [picture(game, "WeeklyRewardsFrame", rect=row_rect(game, (kind, 1), (kind, 3)), scale=1.8, pad=10, behind=True) for kind in (3, 1)]
    return strip(rows, 1, 6)


def strip(pictures, columns, gap=8):
    """Pictures of one size side by side, in rows."""
    w, h = pictures[0].size
    rows = (len(pictures) + columns - 1) // columns
    sheet = Image.new("RGB", (columns * (w + gap) - gap, rows * (h + gap) - gap), (8, 8, 9))
    for index, one in enumerate(pictures):
        sheet.paste(one, ((index % columns) * (w + gap), (index // columns) * (h + gap)))
    return sheet


# Reward day with S-tier rewards. `styles`: each slot opens in its own (the addon picks one style for all).
BEST = """
W.best = {}
local tier = W.BGV.Bis.Tier
W.BGV.Bis.Tier = function(itemID, spec) return W.best[itemID] or tier(itemID, spec) end
function W.BestDay(styles, tiers)
    W.TurnWeek() W.PlaceVault()
    for _, activity in ipairs(W.week.last) do
        activity.progress, activity.level = 99, 10
    end
    W.RollRewards(true)
    for index, activity in ipairs(W.week.last) do
        W.best[activity.rewards[1].id] = tiers[(index - 1) % #tiers + 1]
    end
    if styles then
        local at = 0
        W.BGV.Case.Choice = function() at = at % #styles + 1 return styles[at] end
    end
    WeeklyRewards_Show()
end
-- how long ago the slot's reward landed
function W.Landed(slot)
    local fx = slot.bgvFX
    return fx and fx.landedAt and GetTime() - fx.landedAt or -1
end
function W.Slots()
    local list = {}
    for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
        if slot.type ~= 5 then list[#list + 1] = slot end
    end
    return list
end
"""


@scene
def best(game):
    """An S-tier reward's landing, moment by moment, in a few styles."""
    game.do(BEST + "BetterGreatVaultDB.vaultStyle = 'vault' W.BestDay({ 'vault', 'bandit', 'arcane', 'frost' }, { 'S', 'S', 'S', 'S' })")
    slots = [1, 2, 3, 4]
    shots = {slot: [] for slot in slots}
    moments = [0.0, 0.08, 0.2, 0.4, 0.75, 1.3, 2.4, 3.6]
    taken = {slot: 0 for slot in slots}
    for _ in range(900):
        game.lua.globals().EJModel.Step()
        for slot in slots:
            since = game.lua.eval("W.Landed(W.Slots()[%d])" % slot)
            if taken[slot] < len(moments) and since >= moments[taken[slot]]:
                taken[slot] += 1
                shots[slot].append(picture(game, "WeeklyRewardsFrame", rect=tuple(game.lua.eval("{W.Rect(W.Slots()[%d])}" % slot).values()), scale=1.5, pad=14, behind=None))
    return strip([one for slot in slots for one in shots[slot]], len(moments))


@scene
def beststyles(game):
    """Every opening style 1.3 s after an S-tier reward landed, and at rest after it."""
    ids = [style["id"] for style in rc.lua_to_py(game.lua.eval("W.BGV.Case.STYLES"))]
    shots = []
    for start in range(0, len(ids), 9):
        some = (ids[start:start + 9] + ids[:9])[:9]
        one = Game(ARGS.lang, ARGS.skin, ARGS.setup) if start else game
        one.do(BEST + "W.BestDay({ %s }, { 'S' })" % ", ".join("'%s'" % style for style in some))
        now, later = {}, {}
        for _ in range(900):
            one.lua.globals().EJModel.Step()
            for index in range(9):
                since = one.lua.eval("W.Landed(W.Slots()[%d])" % (index + 1))
                for found, moment in ((now, 1.3), (later, 5.0)):
                    if index not in found and since >= moment:
                        rect = tuple(one.lua.eval("{W.Rect(W.Slots()[%d])}" % (index + 1)).values())
                        img = picture(one, "WeeklyRewardsFrame", rect=rect, scale=1.1, pad=4)
                        ImageDraw.Draw(img).text((4, 2), one.lua.eval("W.Slots()[%d].bgvFX.styleID" % (index + 1)), fill=(255, 255, 255))
                        found[index] = img
            if len(later) == 9:
                break
        one.check()
        for index in range(len(ids[start:start + 9])):
            shots += [now[index], later[index]]
    return strip(shots, 10, 6)


@scene
def bestday(game):
    """The whole window a second after the rewards landed: some S-tier, some not."""
    game.do(BEST + "W.BestDay(nil, { 'S', 'A', 'B', 'C', 'S', 'A' })")
    while game.lua.eval("W.Landed(W.Slots()[1])") < 0.9:
        game.lua.globals().EJModel.Step()
    return vault_picture(game)


# This week's vault, last seen a few activities ago.
UNLOCK = """
W.BGV.Characters.Week().shown = { Raid1 = 3, Raid2 = 3, Raid3 = 3, Activities1 = 3, Activities2 = 3, Activities3 = 3, World1 = 1, World2 = 1, World3 = 1 }
WeeklyRewards_Show()
"""


def row_rect(game, first, last):
    a, b = (tuple(game.lua.eval("{W.Rect(WeeklyRewardsFrame:GetActivityFrame(%d, %d))}" % where).values()) for where in (first, last))
    return a[0], b[1], b[2], a[3]


def moments(game, times, first, last, scale):
    """The slots from `first` to `last`, at each of the times (seconds after the window opened)."""
    shots, now = [], 0
    for moment in times:
        while now < moment - 1e-6:
            game.lua.globals().EJModel.Step()
            now += 1 / 60
        put_art_behind(game)
        img = picture(game, "WeeklyRewardsFrame", rect=row_rect(game, first, last), scale=scale, pad=8, behind=True)
        ImageDraw.Draw(img).text((6, 2), "%.2f s" % moment, fill=(255, 255, 255))
        shots.append(img)
    return shots


@scene
def unlock(game):
    """What changed since the last visit: the raid row, moment by moment."""
    game.do(UNLOCK)
    return strip(moments(game, (0.0, 0.6, 0.85, 1.15, 1.3, 1.42, 1.55, 1.7, 1.8, 1.88, 1.96, 2.05, 2.2, 2.4, 2.7, 3.2),
                         (3, 2), (3, 3), 1.4), 3, 6)


@scene
def unlockclose(game):
    """One slot of it, close up."""
    game.do(UNLOCK)
    return strip(moments(game, (0.0, 0.62, 0.85, 1.1, 1.3, 1.42, 1.7, 1.86, 1.96, 2.05, 2.2, 2.4), (3, 2), (3, 2), 2.6), 4, 6)


@scene
def count(game):
    """A slot that stays locked: its count goes on, and the light on its card's edge with it."""
    game.do(UNLOCK)
    return strip(moments(game, (0.0, 0.3, 0.62, 0.7, 0.78, 0.86, 0.94, 1.1, 1.35, 1.6, 1.8, 2.2), (3, 3), (3, 3), 2.6), 4, 6)


@scene
def unlockwindow(game):
    """The whole window in the middle of it."""
    game.do(UNLOCK).run(1.85)
    return vault_picture(game)


# The last of the nine slots unlocks.
NINE = """
W.Progress(3, 1) W.Progress(1, 3) W.Progress(6, 5) EJModel.Run(2)
W.BGV.Characters.Week().shown = { Raid1 = 6, Raid2 = 6, Raid3 = 6, Activities1 = 8, Activities2 = 8, Activities3 = 8, World1 = 7, World2 = 7, World3 = 7 }
WeeklyRewards_Show()
"""


def allnine_at(game, times, scale):
    shots, now = [], 0
    for moment in times:
        while now < moment - 1e-6:
            game.lua.globals().EJModel.Step()
            now += 1 / 60
        put_art_behind(game)
        img = picture(game, "WeeklyRewardsFrame", scale=scale, pad=30, behind=True)
        ImageDraw.Draw(img).text((6, 2), "%.2f s" % moment, fill=(255, 255, 255))
        shots.append(img)
    return shots


@scene
def allnine(game):
    """The week's nine slots all unlocked: two lights run down the frame, every row lights up."""
    game.do(NINE)
    return strip(allnine_at(game, (2.0, 2.95, 3.3, 3.5, 3.65, 3.8, 3.95, 4.15, 4.35, 4.6, 5.0, 6.4), 0.62), 3, 6)


# A week with nothing done yet, from before the login on.
EMPTY = """
for _, activity in ipairs(EJModel.weekly.activities) do activity.progress, activity.level = 0, 0 end
C_WeeklyRewards.GetActivityEncounterInfo = function() return {} end
"""


def empty_week():
    game = Game(ARGS.lang, ARGS.skin, ARGS.setup + EMPTY)
    return game.do("WeeklyRewards_Show()").run(1)


@scene
def replay(_):
    """/bgv replay with nine locked slots: the lights over the cards as they are, a skin's or Blizzard's."""
    game = empty_week().do("W.Slash('replay')")
    return strip(allnine_at(game, (1.9, 2.3, 2.7), 1.0), 1, 6)


@scene
def replayclose(_):
    """Two of them, close up: the light on a card's corners."""
    game = empty_week().do("W.Slash('replay')")
    return strip(moments(game, (1.0, 1.75, 1.95, 2.3), (3, 1), (3, 2), 2.2), 2, 6)


@scene
def popup(game):
    """The minimap button's popup."""
    game.do("W.Point(BetterGreatVaultMinimapButton)").run(1)
    return picture(game, "BetterGreatVaultMinimapPopup")


@scene
def popupalts(game):
    """The popup, with rewards waiting on other characters."""
    game.do("W.Alts() W.Point(BetterGreatVaultMinimapButton)").run(1)
    return picture(game, "BetterGreatVaultMinimapPopup")


@scene
def table(game):
    game.do("BetterGreatVault_OnBinding('loot')").run(4)
    return picture(game, "BetterGreatVaultLootTable")


@scene
def characters(game):
    """The loot table's page of the account's characters."""
    game.do("W.Alts() W.BGV.LootTable.ShowCharacters()").run(2)
    return picture(game, "BetterGreatVaultLootTable")


@scene
def news(game):
    """What's new, as /bgv news shows it."""
    game.do("W.Slash('news')").run(0.5)
    return picture(game, "BetterGreatVaultNews")


@scene
def settings(game):
    """The settings page from top to bottom, a screen beside a screen."""
    game.do("""BetterGreatVault_OnBinding('settings')
        SettingsPanel:SetSize(665, 1040)
        SettingsPanel:SetPoint("CENTER")
        W.settingsPage:ClearAllPoints()
        W.settingsPage:SetPoint("TOPLEFT", SettingsPanel, "TOPLEFT")
        W.settingsPage:SetSize(665, 1040)
        for _, child in ipairs(W.settingsPage.__children) do
            if child.__kind == "ScrollFrame" then SettingsScroll = child end
        end""").run(1)
    shots = []
    game.do("W.settingsPage.bgvFit()").run(0.5)
    content = game.lua.eval("SettingsScroll:GetVerticalScrollRange()") + 1040
    for index in range(int(min(content, 2900) // 1000) + 1):
        game.do("SettingsScroll:SetVerticalScroll(%d)" % (index * 1000)).run(0.2)
        shots.append(picture(game, "SettingsScroll", scale=1, pad=4))
    return strip(shots, len(shots))


@scene
def sketches(game, keys=("changes", "track", "maxlevel", "alts", "turn")):
    """The settings page's sketches, as pointing at an option shows them."""
    shots = []
    for key in keys:
        game.do("""SketchOwner = SketchOwner or {}
        if SketchOwner["%(key)s"] == nil then
            local owner = CreateFrame("Button", nil, UIParent)
            owner:SetSize(200, 20)
            owner:SetPoint("CENTER", 0, 200)
            W.BGV.SettingsPreview.Attach(owner, "%(key)s", "%(key)s")
            SketchOwner["%(key)s"] = owner
        end
        W.Point(SketchOwner["%(key)s"])""" % {"key": key}).run(0.5)
        shots.append(picture(game, "BetterGreatVaultSettingsPreview"))
        game.do("W.Point(nil)").run(0.1)
    tall = max(shot.size[1] for shot in shots)
    even = []
    for shot in shots:
        page = Image.new("RGB", (shot.size[0], tall), (22, 20, 19))
        page.paste(shot, (0, 0))
        even.append(page)
    return strip(even, 3)


@scene
def database(game):
    game.do("W.Slash('db')").run(4)
    return picture(game, "BetterGreatVaultLootTable")


ARGS = argparse.Namespace(art=None)


def main():
    global ARGS
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("scenes", help=", ".join(SCENES))
    parser.add_argument("--lang")
    parser.add_argument("--skin")
    parser.add_argument("--art")
    parser.add_argument("--setup", default="", help="Lua run before the addon loads (settings: BetterGreatVaultCharDB.x = ...)")
    ARGS = parser.parse_args()
    os.makedirs(OUT, exist_ok=True)
    for name in ARGS.scenes.split(","):
        game = Game(ARGS.lang, ARGS.skin, ARGS.setup)
        img = SCENES[name](game)
        path = os.path.join(OUT, "ui_%s%s%s.png" % (name, "_" + ARGS.lang if ARGS.lang else "", "_" + ARGS.skin if ARGS.skin else ""))
        img.save(path)
        print("wrote", path, img.size)
        game.check()


if __name__ == "__main__":
    main()
