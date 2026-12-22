"""The textures of the vault's moments (Media\\*.tga): the sheen that crosses an S-tier reward's icon
(Case.lua), and the lock and the card's gold line of a slot that unlocks (Changes.lua). Drawn with numpy,
four times as large, and shrunk.
Run: python make_moment_media.py <addon root> <preview dir>
"""
import os
import sys

import numpy as np
from PIL import Image

import make_extras_media as media


def sheen(size=64):
    """A slanted band of light, clear before it reaches the texture's sides: the texture slides over the
    icon (its texture coordinates move), and past its edge the edge's pixels are drawn on and on."""
    n = size * media.SS
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    x, y = (xx + 0.5) / n, (yy + 0.5) / n
    across = (x - 0.5) + (y - 0.5) * 0.42      # leaning to the right at the top
    core = np.exp(-(across / 0.055) ** 2)
    halo = np.exp(-(across / 0.12) ** 2) * 0.45
    alpha = np.clip(core + halo, 0, 1) * np.clip((0.5 - abs(x - 0.5)) / 0.06, 0, 1)
    return np.concatenate([np.ones((n, n, 3), np.float32), alpha[..., None]], -1), size


# --- the vault's lock -------------------------------------------------------------------------------------------
# Drawn in the units of a slot's lock, on which it lies: measured on Blizzard's art, its plate is an octagon
# 15.9 from the middle to a side, in a dark groove up to 19.6, in a collar up to 23.4, with four bolts on the
# diagonals out to 37.2. The colours are the bright ones of the window's emblem, which is the same lock 1.495
# times as large; a locked slot's is the same again, dark and without colour (the texture's own tint does that).
PLATE, GROOVE, COLLAR, BOLT, BOLT_HALF = 15.9, 19.6, 23.4, 37.2, 6.7


def field(units, size):
    n = size * media.SS
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    return ((xx + 0.5) / n * 2 - 1) * units, (1 - (yy + 0.5) / n * 2) * units


def octagon(x, y):
    """How far out a point is, counted to the octagon's sides."""
    return np.maximum(np.maximum(abs(x), abs(y)), (abs(x) + abs(y)) / np.sqrt(2))


def inside(distance, soft=0.22):
    """1 where `distance` is below 0, with an edge that isn't jagged."""
    return np.clip(0.5 - distance / soft, 0, 1)


def over(base, rgb, alpha):
    alpha = alpha[..., None]
    total = alpha + base[..., 3:] * (1 - alpha)
    color = np.where(total > 1e-4, (rgb * alpha + base[..., :3] * base[..., 3:] * (1 - alpha)) / np.maximum(total, 1e-4), 0)
    return np.concatenate([color, total], -1)


def shade(color, tone):
    return np.clip(np.array(color, np.float32) * tone[..., None], 0, 1)


def facets(x, y):
    """The light on the octagon's eight sides, from the upper left: 1 on the brightest, -1 on the darkest."""
    side = np.round(np.arctan2(y, x) / (np.pi / 4)) * (np.pi / 4)
    return np.cos(side - np.radians(118))


def stone(x, y, seed):
    """Soft clouds, as on worn stone: about -1 to 1."""
    rng = np.random.default_rng(seed)
    out = np.zeros_like(x)
    for wave, weight in ((0.16, 1.0), (0.33, 0.6), (0.7, 0.3)):
        for _ in range(4):
            turn, shift = rng.uniform(0, 2 * np.pi, 2)
            out += weight * np.sin((x * np.cos(turn) + y * np.sin(turn)) * wave * rng.uniform(0.7, 1.4) + shift)
    return out / np.abs(out).max()


CREAM, IRON, GOLD = (0.90, 0.83, 0.675), (0.185, 0.172, 0.14), (0.93, 0.68, 0.24)


def lock_body(size=256, units=40):
    x, y = field(units, size)
    rgba = np.zeros(x.shape + (4,), np.float32)
    o, light = octagon(x, y), facets(x, y)
    for sx, sy in ((-1, 1), (1, 1), (-1, -1), (1, -1)):
        along = (x * sx + y * sy) / np.sqrt(2)
        across = (y * sx - x * sy) / np.sqrt(2) * sx          # towards the light, on every bolt
        round_ = np.clip(across / BOLT_HALF, -1, 1)
        # a metal cylinder: a bright line above its middle, dark below
        tone = 0.33 + 0.74 * np.exp(-((round_ - 0.28) / 0.46) ** 2) + 0.12 * round_
        shaft = inside(np.maximum(np.maximum(18 - along, along - 31.2), abs(across) - BOLT_HALF))
        rgba = over(rgba, shade(GOLD, tone * (0.72 + 0.28 * np.clip((along - 23) / 6, 0, 1))), shaft)
        band = inside(np.maximum(np.maximum(30.9 - along, along - 33.4), abs(across) - BOLT_HALF * 0.93))
        rgba = over(rgba, shade((0.16, 0.075, 0.04), 0.8 + 0.5 * tone), band)
        bulge = 0.9 * np.sqrt(np.clip(1 - round_ ** 2, 0, 1))
        cap = inside(np.maximum(np.maximum(33.2 - along, along - (BOLT - 0.9 + bulge)), abs(across) - BOLT_HALF * 1.03))
        rim = np.exp(-((along - (BOLT - 1.2)) / 0.9) ** 2)
        rgba = over(rgba, shade(GOLD, tone * 1.12 + 0.35 * rim * np.clip(round_ + 0.6, 0, 1)), cap)
    # the collar's shadow on the bolts, then the collar: a bevel outside, a lit edge at the groove
    rgba = over(rgba, np.zeros(3, np.float32), inside(o - (COLLAR + 0.9), 1.6) * 0.6)
    tone = 0.83 + 0.13 * light + 0.035 * stone(x, y, 3)
    tone += 0.16 * light * np.exp(-((o - COLLAR + 0.9) / 0.7) ** 2) + 0.12 * np.exp(-((o - GROOVE - 0.6) / 0.5) ** 2) * (0.4 - light)
    rgba = over(rgba, shade(CREAM, tone), inside(o - COLLAR))
    rgba = over(rgba, shade(IRON, 1 - 0.45 * light * np.exp(-((o - GROOVE) / 1.1) ** 2)), inside(o - GROOVE))
    return rgba, size


def keyhole(x, y):
    """How far outside the keyhole a point is: a round hole above a widening slot."""
    slot = np.maximum(abs(x) - (3.2 + 0.085 * (3.0 - y)), np.maximum(y - 3.0, -9.1 - y))
    return np.minimum(np.hypot(x, y - 3.9) - 5.4, slot)


def lock_plate(size=128, units=20):
    x, y = field(units, size)
    rgba = np.zeros(x.shape + (4,), np.float32)
    o, light, hole = octagon(x, y), facets(x, y), keyhole(x, y)
    tone = 0.84 + 0.05 * light * np.clip(o / PLATE, 0, 1) + 0.075 * stone(x, y, 8)
    tone += 0.17 * light * np.exp(-((o - PLATE + 0.7) / 0.6) ** 2)                  # the bevel round it
    tone += np.exp(-(hole / 0.55) ** 2) * np.where(y < -6, 0.12, 0.02)             # the keyhole's lit lip
    rgba = over(rgba, shade(CREAM, tone), inside(o - PLATE))
    rgba = over(rgba, np.array((0.012, 0.011, 0.010), np.float32), inside(hole))
    return rgba, size


def lock_key(size=128, units=20):
    """The keyhole lit from inside, white (tinted in the game), a little smaller than the hole, whose dark edge
    keeps it apart from the bright plate."""
    x, y = field(units, size)
    hole = keyhole(x, y) + 0.75
    alpha = inside(hole, 0.5) * (0.8 + 0.2 * np.clip(-hole / 2.2, 0, 1))
    return np.concatenate([np.ones(x.shape + (3,), np.float32), alpha[..., None]], -1), size


def card_glow(width=256, height=128):
    """A soft gold line round a slot's card, white here: over the card (219 x 126) and 12 more on every side.
    Its frame, on Blizzard's art, runs 2.2 inside the slot, its corners cut by 10.5."""
    w, h = width * media.SS, height * media.SS
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    x, y = (xx + 0.5) / w * 243 - 121.5, (yy + 0.5) / h * 150 - 75
    half_w, half_h, cut = 107.3, 60.6, 10.5
    out = np.maximum(np.maximum(abs(x) - half_w, abs(y) - half_h), (abs(x) + abs(y) - half_w - half_h + cut) / np.sqrt(2))
    core = np.exp(-(out / 1.15) ** 2)
    halo = 0.42 * np.exp(-np.clip(out, 0, None) / 3.4) * np.exp(np.clip(out, None, 0) / 6.5)
    fade = np.clip(np.minimum(121.5 - abs(x), 75 - abs(y)) / 5, 0, 1)      # nothing at the texture's own edge
    alpha = np.clip(core * 0.85 + halo, 0, 1) * fade
    return np.concatenate([np.ones((h, w, 3), np.float32), alpha[..., None]], -1), (width, height)


def square_glow(width=256, height=128):
    """The same line round a skin's own card, a plain square: on its very edge, over a card of 211 x 118
    (EllesmereUI's; a little stretched on others) and 12 more on every side."""
    w, h = width * media.SS, height * media.SS
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    x, y = (xx + 0.5) / w * 235 - 117.5, (yy + 0.5) / h * 142 - 71
    dx, dy = abs(x) - 105, abs(y) - 58.5
    out = np.hypot(np.clip(dx, 0, None), np.clip(dy, 0, None)) + np.minimum(np.maximum(dx, dy), 0)
    core = np.exp(-(out / 1.15) ** 2)
    halo = 0.42 * np.exp(-np.clip(out, 0, None) / 3.4) * np.exp(np.clip(out, None, 0) / 6.5)
    fade = np.clip(np.minimum(117.5 - abs(x), 71 - abs(y)) / 5, 0, 1)
    alpha = np.clip(core * 0.85 + halo, 0, 1) * fade
    return np.concatenate([np.ones((h, w, 3), np.float32), alpha[..., None]], -1), (width, height)


def card_mask(width=128, height=64):
    """The card's shape over the slot, to keep the light that crosses it within its cut corners."""
    w, h = width * media.SS, height * media.SS
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    x, y = (xx + 0.5) / w * 219 - 109.5, (yy + 0.5) / h * 126 - 63
    half_w, half_h, cut = 107.3, 60.6, 10.5
    out = np.maximum(np.maximum(abs(x) - half_w, abs(y) - half_h), (abs(x) + abs(y) - half_w - half_h + cut) / np.sqrt(2))
    return np.concatenate([np.ones((h, w, 3), np.float32), inside(out, 1.6)[..., None]], -1), (width, height)


def save(rgba, name, size):
    if isinstance(size, int):
        media.save(rgba, name, size)
        return
    alpha = np.asarray(Image.fromarray(rgba[..., 3].astype(np.float32), "F").resize(size, Image.Resampling.LANCZOS))
    out = np.concatenate([np.ones(alpha.shape + (3,), np.float32), np.clip(alpha, 0, 1)[..., None]], -1)
    img = Image.fromarray((out * 255 + 0.5).astype(np.uint8), "RGBA")
    img.save(os.path.join(media.OUT, name + ".tga"))
    big = Image.new("RGBA", size, (34, 31, 30, 255))
    big.alpha_composite(img)
    big.convert("RGB").resize((size[0] * 3, size[1] * 3), Image.Resampling.LANCZOS).save(os.path.join(media.PREVIEW, name + ".png"))
    print("%-16s %4d x %d px  %d KB" % (name, size[0], size[1], size[0] * size[1] * 4 // 1024))


def main():
    for name, draw in (("CaseSheen", sheen), ("VaultLock", lock_body), ("VaultLockPlate", lock_plate), ("VaultLockKey", lock_key),
                       ("VaultCardGlow", card_glow), ("VaultCardGlowSquare", square_glow), ("VaultCardMask", card_mask)):
        rgba, size = draw()
        save(rgba, name, size)


if __name__ == "__main__":
    main()
