"""The corners of the vault's slots, in every state they go through, on Blizzard's window and as the big UI addons
leave it (skins.lua), by the real places of everything drawn (render/geometry.lua). Blizzard's card, and so the
addon's gates, have their corners cut off; the cards of EllesmereUI and GW2 UI are square. So:

- nothing square shows behind a card whose corners are cut;
- the gold line on a card's edge has the card's own shape, and lies on that card;
- EllesmereUI's green bar never shows on a slot of the addon's;
- what a skin marks the selected reward with is back once the gates are away.

python corners_test.py [SKIN ...]     default, elvui, ndui, gw2, ellesmere
"""
import concurrent.futures
import functools
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

LOOK = """
local CARD, TILE, GREEN = "evergreen-weeklyrewards-reward-", "characterupdate_background", { 0.25, 0.85, 0.45 }
Faults, Looks, Lines = {}, 0, { cut = 0, square = 0 }

local function Named(item, name)
    return tostring(item.file or item.atlas or ""):find(name, 1, true) ~= nil
end

-- drawn there: inside its place and what clips it, and left there by its masks (a hole in the gates leaves nothing)
local function Covers(item, x, y)
    local r, c = item.rect, item.clip
    if not (x > r[1] and x < r[2] and y > r[3] and y < r[4] and x > c[1] and x < c[2] and y > c[3] and y < c[4]) then
        return false
    end
    for _, mask in ipairs(item.masks) do
        local m = mask.rect
        if MaskAt(tostring(mask.file), tostring(mask.wrap), (x - m[1]) / (m[2] - m[1]), (m[4] - y) / (m[4] - m[3])) < 0.5 then
            return false
        end
    end
    return true
end

-- the line runs 12 outside the card's sides (Changes.lua's MARGIN)
local function Lies(line, l, b, t, left)
    return math.abs(line.rect[4] - t - 12) < 0.6 and math.abs(line.rect[3] - b + 12) < 0.6
        and (not left or math.abs(line.rect[1] - l + 12) < 0.6)
end

function Corners(where)
    for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
        if slot.type ~= 5 and slot:IsVisible() then
            Looks = Looks + 1
            local function Fault(text)
                local key = string.format("%s: slot %d/%d: %s", where, slot.type, slot.index, text)
                Faults[key] = (Faults[key] or 0) + 1
            end
            if slot.bgvClaim and slot.bgvFX.phase == "open" and (slot.backdrop or slot.euiSelected or slot):GetAlpha() ~= 1 then
                Fault("the skin can't mark an open reward as selected")
            end
            local list = W.Snapshot(slot)
            local l, r, b, t = W.Rect(slot)
            for _, side in ipairs({ { "top left", l, 1, t, -1 }, { "top right", r, -1, t, -1 }, { "bottom left", l, 1, b, 1 }, { "bottom right", r, -1, b, 1 } }) do
                -- one place in the corner that is cut off, and one beside it, on either card
                local x = side[2] + 4.5 * side[3]
                local off, on = side[4] + 4.5 * side[5], side[4] + 14 * side[5]
                local cut, square, cutLine, squareLine
                for _, item in ipairs(list) do
                    if not item.lines then
                        local alpha = item.alpha * (item.solid and item.solid[4] or 1) * (item.gradient and 1 or item.color[4])
                        if Named(item, "VaultCardGlowSquare") then
                            squareLine = alpha >= 0.06 and Covers(item, x, off) and item or squareLine
                        elseif Named(item, "VaultCardGlow") then
                            cutLine = alpha >= 0.06 and Covers(item, x, off) and item or cutLine
                        elseif Named(item, CARD) then
                            cut = alpha >= 0.05 and Covers(item, x, on) and item or cut
                        elseif (item.solid or Named(item, TILE) or Named(item, "WHITE8X8")) and alpha >= 0.03 and Covers(item, x, off) then
                            if not square or item.rect[2] - item.rect[1] > square.rect[2] - square.rect[1] then
                                square = item
                            end
                        end
                        local s = item.solid
                        if s and alpha >= 0.03 and s[1] == GREEN[1] and s[2] == GREEN[2] and s[3] == GREEN[3] then
                            Fault("the skin's green bar")
                        end
                    end
                end
                local left = side[3] == 1
                if cut and square then
                    Fault("something square behind the cut corner, " .. side[1])
                end
                if cutLine then
                    Lines.cut = Lines.cut + 1
                    if square or not cut then
                        Fault("a line with cut corners on a square card, " .. side[1])
                    elseif not Lies(cutLine, l, b, t, left) then
                        Fault("the line lies off the card, " .. side[1])
                    end
                end
                if squareLine then
                    Lines.square = Lines.square + 1
                    if cut or not square then
                        Fault("a square line on a card with cut corners, " .. side[1])
                    elseif not Lies(squareLine, square.rect[1], square.rect[3], square.rect[4], left) then
                        Fault("the line lies off the skin's card, " .. side[1])
                    end
                end
            end
        end
    end
end

-- `seconds` of it, every frame
function Watch(where, seconds)
    Corners(where)
    for _ = 1, seconds * 60 do
        EJModel.Step()
        Corners(where)
    end
end
"""

# (what it is, before the login, what the player does and for how long it's watched)
SHOWN = """W.BGV.Characters.Week().shown = { Raid1 = 3, Raid2 = 3, Raid3 = 3, Activities1 = 3, Activities2 = 3, Activities3 = 3,
    World1 = 1, World2 = 1, World3 = 1 }"""
NOTHING_DONE = """for _, activity in ipairs(EJModel.weekly.activities) do activity.progress, activity.level = 0, 0 end
    C_WeeklyRewards.GetActivityEncounterInfo = function() return {} end"""
VISITS = [
    ("what changed", "", [(SHOWN + " WeeklyRewards_Show()", 4.2),
                          ("W.Point(WeeklyRewardsFrame:GetActivityFrame(3, 1).bgvHit)", 1.5), ("W.Point(nil)", 1.5),
                          ("HideUIPanel(WeeklyRewardsFrame) EJModel.Run(1) WeeklyRewards_Show()", 0.5)]),
    ("progress while it's open", "", [("WeeklyRewards_Show()", 1), ("W.Progress(3, 1) W.Progress(1, 1)", 0.4), ("W.Progress(1, 2)", 4)]),
    ("a replay with nine locked slots", NOTHING_DONE, [("WeeklyRewards_Show()", 0.5), ("W.Slash('replay')", 4)]),
    ("all nine", "", [("W.Progress(3, 1) W.Progress(1, 3) W.Progress(6, 5) EJModel.Run(2) " + SHOWN + " WeeklyRewards_Show()", 7.2)]),
    ("reward day", "", [("WeeklyRewards_Show() EJModel.Run(3) HideUIPanel(WeeklyRewardsFrame) W.TurnWeek() W.PlaceVault()"
                         " W.RollRewards(true) WeeklyRewards_Show()", 7),
                        ("WeeklyRewardsFrame:SelectActivity(WeeklyRewardsFrame:GetActivityFrame(3, 1))", 0.5),
                        ("W.Point((WeeklyRewardsFrame.ConcessionsFrame.Rewards:GetChildren()))", 2.5), ("W.Point(nil)", 2.5)]),
    ("rewards away from the vault", "", [("W.TurnWeek() W.PlaceVault() W.RollRewards(true) W.week.interacting = false"
                                          " EJModel.weekly.canClaim = false WeeklyRewards_Show()", 4)]),
    ("animations off", "BetterGreatVaultCharDB = { disableAnimations = true }", [("WeeklyRewards_Show()", 0.5)]),
]


@functools.lru_cache(None)
def mask_file(name):
    from PIL import Image
    import whole_test
    return Image.open(os.path.join(whole_test.ROOT, "Media", name.replace("/", "\\").split("\\")[-1] + ".tga")).convert("RGBA").getchannel("A")


def mask_at(name, wrap, across, down):
    """How much a mask of the addon's leaves (0 to 1) at a place in it, or beside it."""
    if "BetterGreatVault" not in name:
        return 1
    if not (0 <= across < 1 and 0 <= down < 1):
        return 1 if wrap == "CLAMPTOWHITE" else 0
    picture = mask_file(name)
    return picture.getpixel((int(across * picture.width), int(down * picture.height))) / 255


def visit(job):
    """The faults of one skin, set up before the addon (`first`) or after it."""
    import whole_test
    skin, first = job
    faults, looks, lines = [], 0, {"cut": 0, "square": 0}
    for name, setup, steps in VISITS:
        lua = whole_test.game()
        lua.globals().TextWidth = lambda text, size: len(text) * size * 0.5
        lua.globals().MaskAt = mask_at
        lua.execute(whole_test.read(os.path.join(HERE, "render", "geometry.lua")))
        lua.execute(setup)
        if skin != "default":
            lua.execute(whole_test.read(os.path.join(HERE, "skins.lua")))
            if first:
                lua.eval("W.SkinOnLoad")(skin)
        lua.eval("W.Load")(whole_test.toc_files())
        lua.execute("W.Login() EJModel.Run(6) W.PlaceVault()")
        if skin != "default" and not first:
            lua.eval("W.Skin")(skin)
        lua.execute(LOOK)
        for action, seconds in steps:
            lua.execute(action)
            lua.eval("Watch")(name, seconds)
        where = "%s%s, " % (skin, "" if skin == "default" else " before the addon" if first else " after the addon")
        faults += [where + "%s (%d times)" % (text, count) for text, count in lua.eval("Faults").items()]
        faults += [where + "%s: %s" % (name, caught["message"]) for caught in lua.eval("W.BGV.errors").values()]
        faults += [where + "%s: %s" % (name, text) for text in whole_test.errors(lua)]
        looks += lua.eval("Looks")
        for shape in lines:
            lines[shape] += lua.eval("Lines")[shape]
    if not lines["cut"] or bool(lines["square"]) != (skin in ("gw2", "ellesmere")):
        faults.append("%s: not every line was seen: %s" % (skin, lines))
    return faults, looks


def main():
    skins = sys.argv[1:] or ["default", "elvui", "ndui", "gw2", "ellesmere"]
    jobs = [(skin, first) for skin in skins for first in ((False,) if skin == "default" else (False, True))]
    faults, looks = [], 0
    with concurrent.futures.ProcessPoolExecutor(max_workers=min(len(jobs), 6)) as pool:
        for found, seen in pool.map(visit, jobs):
            faults += found
            looks += seen
    for fault in sorted(faults):
        print("CORNERS FAIL: " + fault)
    print("corners: %d looks at a slot, %d visits" % (looks, len(jobs) * len(VISITS)))
    print("%d FAILED" % len(faults) if faults else "corners checks passed")
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main())
