"""What changed since the vault was last open (Changes.lua), in the whole game's model (whole.lua): a locked
slot's count goes on from what the window last showed, and the light on its card's edge with it; a slot unlocked
meanwhile unlocks on screen, each once; and with all nine unlocked, once a week, the lights run down the window's
frame. Nothing of it stays on the slots. On Blizzard's window and as the big UI addons leave it (skins.lua).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import whole_test  # noqa: E402

RAID, DUNGEONS, WORLD = 3, 1, 6
CUT, SQUARE = "VaultCardGlow", "VaultCardGlowSquare"
STATE = """
-- the light on a slot's card: its shape, how bright it is, and how much of the card's width it has come
local function Light(slot)
    local file, bright, lit = "", 0, 0
    for shape, light in pairs(slot.bgvLights or {}) do
        if light:IsVisible() and light.edge:GetAlpha() > bright then
            file, bright = shape.file, light.edge:GetAlpha()
            -- (the line ends 8 short of it, and starts 12 outside the card)
            lit = light.edge.tip:IsShown() and (light.edge.line:GetWidth() + 8 - 12) / light.width or 1
        end
    end
    return file, bright, lit
end
-- the addon's own pictures that can be seen on it
local function Pictures(frame)
    local count = 0
    for _, region in ipairs(frame.__regions or {}) do
        if region.__owner == "addon" and region.__kind == "Texture" and region:IsShown() and region:GetAlpha() > 0 then
            count = count + 1
        end
    end
    for _, child in ipairs(frame.__children or {}) do
        if child:IsShown() and child:GetAlpha() > 0 then
            count = count + Pictures(child)
        end
    end
    return count
end
-- how much of what a skin has round it shows
local function Skin(slot)
    if slot.backdrop then
        return slot.backdrop:GetAlpha()
    end
    for _, child in ipairs({ slot:GetChildren() }) do
        if child._euiTileBg then
            return child:GetAlpha()
        end
    end
    return -1
end
function State(kind, index)
    local slot = WeeklyRewardsFrame:GetActivityFrame(kind, index)
    local change, fx, over = slot.bgvChange, slot.bgvFX, slot.bgvUnlock
    local light, bright, lit = Light(slot)
    return {
        playing = change ~= nil and change.playing or false,
        unlocking = W.BGV.Changes.Owns(slot),
        at = change and change.at or 0,
        text = slot.bgvText:IsShown(),
        progress = slot.bgvProgress:GetText(),
        over = over ~= nil and over:IsShown() or false,
        count = over and over.before.progress:GetText() or "",
        after = over and over.after.progress:GetText() or "",
        lock = over ~= nil and over.lock:IsShown() or false,
        light = light, bright = bright, lit = lit,
        pictures = Pictures(slot),
        card = over ~= nil and over.before.card:IsShown() or false,
        copy = over ~= nil and over.before.skin ~= nil and over.before.skin:IsShown() or false,
        padlock = over ~= nil and over.before.skin ~= nil and over.before.skin.padlock:GetAlpha() or 0,
        gates = fx ~= nil and fx.topDoor ~= nil and fx.topDoor:IsShown() or false,
        phase = fx and fx.phase or "none",
        blizzard = slot.Background:IsShown(),
        skin = Skin(slot),
        shown = (W.BGV.Characters.Week().shown or {})[({ [3] = "Raid", [1] = "Activities", [6] = "World" })[kind] .. index] or -1,
    }
end
function Lights()
    for _, child in ipairs(WeeklyRewardsFrame.__children) do
        if child.__owner == "addon" and #(child.__regions or {}) > 30 then
            return child:IsShown()
        end
    end
    return false
end
function Lit()
    return W.BGV.Characters.Week().lit == true
end
-- all nine slots but `kind`'s last, `short` of it by one
function AlmostAll()
    W.Progress(3, 1) W.Progress(1, 3) W.Progress(6, 4)
end
function Playing()
    local count = 0
    for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
        count = count + (slot.bgvChange and slot.bgvChange.playing and 1 or 0)
    end
    return count
end
"""


class Game:
    def __init__(self, setup="", skin=None, first=False):
        self.lua = lua = whole_test.game()
        lua.execute(setup)
        if skin:
            lua.execute(whole_test.read(os.path.join(whole_test.HERE, "skins.lua")))
            if first:
                lua.eval("W.SkinOnLoad")(skin)
        lua.eval("W.Load")(whole_test.toc_files())
        lua.execute("W.Login() EJModel.Run(8)")
        if skin and not first:
            lua.eval("W.Skin")(skin)
        lua.execute(STATE)

    def do(self, code):
        self.lua.execute(code)
        return self

    def get(self, code):
        return self.lua.eval(code)

    def run(self, seconds):
        self.lua.eval("EJModel.Run")(seconds)
        return self

    def open(self, seconds=0.0):
        self.do("WeeklyRewards_Show()")
        return self.run(seconds) if seconds else self

    def close(self, seconds=0.3):
        self.do("HideUIPanel(WeeklyRewardsFrame)")
        return self.run(seconds)

    def progress(self, kind, count, seconds=2.0):
        self.lua.eval("W.Progress")(kind, count)
        return self.run(seconds) if seconds else self

    def state(self, kind, index):
        return self.lua.eval("State(%d, %d)" % (kind, index))

    def playing(self):
        return self.lua.eval("Playing()")

    def running(self):
        return len(list(self.lua.eval("W.Running()").values()))

    def faults(self):
        found = ["%dx %s" % (count, text) for text, (count, _) in whole_test.errors(self.lua).items()]
        return found + ["caught %dx %s" % (e["count"], e["message"]) for e in self.lua.eval("W.BGV.errors").values()]


def main():
    fails = []
    passed = [0]

    def check(ok, message):
        if ok:
            passed[0] += 1
        else:
            fails.append(message)
            print("CHANGES FAIL: " + message)

    def clean(game, where):
        for fault in game.faults():
            check(False, "%s: %s" % (where, fault))
        check(True, where)

    def at_rest(game, where):
        """Nothing plays or runs, and every slot is as UI.lua shows it: a locked one nothing but its text."""
        check(game.playing() == 0, where + ": nothing plays any more")
        check(game.running() == 0, where + ": nothing runs every frame")
        for kind in (RAID, DUNGEONS, WORLD):
            for index in (1, 2, 3):
                s, name = game.state(kind, index), "%s: slot %d/%d" % (where, kind, index)
                unlocked = game.get("WeeklyRewardsFrame:GetActivityFrame(%d, %d).bgvSlot.unlocked" % (kind, index))
                check(s["text"] and not s["over"], name + " shows its own text, no overlay")
                check(s["light"] == "", name + " has no light on it: " + s["light"])
                check(s["blizzard"] != unlocked, name + " has Blizzard's card only while it's locked")
                if unlocked:
                    check(s["phase"] in ("closed", "none") or game.get("W.BGV.Utils.AnimationsOff()"), name + " is shut")
                    check(s["skin"] <= 0, name + " has nothing of a skin's round its gates")
                else:
                    check(s["pictures"] == 0, name + " is locked, with %d pictures of the addon's on it" % s["pictures"])
                    check(s["skin"] in (-1, 1), name + " is locked, and its skin's card shows")

    # --- the first opening with this version: nothing is replayed, and it's what the next one goes on from
    game = Game()
    game.open()
    check(game.playing() == 0, "nothing plays the first time this version sees the week")
    check(game.state(RAID, 3)["shown"] == 5 and game.state(WORLD, 1)["shown"] == 3, "the week is taken as it stands")
    game.run(1)
    at_rest(game, "first opening")
    game.close()

    # --- a boss and a dungeon more: the third raid slot unlocks, the third dungeon slot's count goes on
    game.progress(RAID, 1).progress(DUNGEONS, 1)
    game.open()
    s = game.state(RAID, 3)
    check(s["unlocking"] and s["over"] and not s["text"] and not s["gates"], "an unlocked slot starts out locked, the overlay in its place")
    check(s["count"] == "5 / 6 Raid Bosses" and s["after"] == "6 / 6 Raid Bosses", "with the count it last showed: %s, %s" % (s["count"], s["after"]))
    check(s["card"] and not s["copy"], "on Blizzard's own locked card")
    d = game.state(DUNGEONS, 3)
    check(d["playing"] and not d["unlocking"] and d["text"], "a locked slot's count plays on the slot itself")
    check(d["progress"].startswith("5 / 8") and d["light"] == "", "from the one it last showed, no light on it yet: %s" % d["progress"])
    check(not game.state(RAID, 1)["playing"] and game.state(RAID, 1)["shown"] == 6, "a slot that was open already just takes the count")
    check(game.playing() == 2, "only what changed plays")
    check(game.running() == 1, "one frame drives it")
    game.run(0.45)
    s, d = game.state(RAID, 3), game.state(DUNGEONS, 3)
    check(d["light"] == CUT and s["light"] == CUT, "the lights come up, in the shape of Blizzard's card")
    check(0.62 < d["lit"] < 0.64 and 0.83 < s["lit"] < 0.85, "as far as the count was: %.3f, %.3f" % (d["lit"], s["lit"]))
    lit = [(d["lit"], d["bright"])]
    for _ in range(5):
        game.run(0.15)
        d = game.state(DUNGEONS, 3)
        lit.append((d["lit"], d["bright"]))
    check(all(a[0] <= b[0] for a, b in zip(lit, lit[1:])) and 0.74 < lit[-1][0] < 0.76 and lit[-1][1] > 0.85,
          "and run on with it: " + ", ".join("%.2f" % part for part, _ in lit))
    check(d["progress"].startswith("6 / 8"), "to the count it has now: %s" % d["progress"])
    s = game.state(RAID, 3)
    check(s["unlocking"] and s["lock"] and 0 < s["bright"] < 0.9, "the lock wakes with its light all round, which it takes over")
    check(s["shown"] == 5, "not counted as shown before it's over")
    game.run(0.5)
    d = game.state(DUNGEONS, 3)
    check(d["playing"] and 0 < d["bright"] < 0.7, "a light on a slot that stays locked goes out again: %.2f" % d["bright"])
    game.run(0.5)
    d = game.state(DUNGEONS, 3)
    check(not d["playing"] and d["pictures"] == 0 and d["shown"] == 6, "and leaves nothing there")
    check(game.state(RAID, 3)["unlocking"], "while the other unlocks")
    game.run(1)
    s = game.state(RAID, 3)
    check(s["shown"] == 6 and s["gates"] and s["text"] and not s["over"], "then it's shown, with its gates and text")
    at_rest(game, "after an unlock")
    regions = game.get("W.regions")
    game.close().open(1)
    check(game.playing() == 0, "it plays once")
    game.close()

    # --- closed before the end: it plays again the next time; one that ended doesn't
    game.progress(WORLD, 1).open(2.2)
    check(game.playing() == 1 and game.state(WORLD, 2)["unlocking"] and game.state(WORLD, 3)["shown"] == 4,
          "the count has played, the unlock is on its way")
    game.close(0)
    check(game.playing() == 0 and game.running() == 0, "closing the window stops it")
    check(game.state(WORLD, 2)["shown"] == 3, "and leaves it for the next time")
    game.run(1).open()
    check(game.playing() == 1 and game.state(WORLD, 2)["unlocking"], "which plays it from the start")
    game.run(4)
    at_rest(game, "after the second try")
    game.close()

    # --- a second unlock on a slot of its own makes no more than its own pieces
    clean(game, "a quiet week")

    # --- with the window open: at once, and what comes in on the way joins in
    game = Game()
    game.open(1)
    game.progress(DUNGEONS, 1, 0)
    check(game.playing() == 1, "progress while it's open plays at once")
    game.run(0.35)
    check(0 < game.state(DUNGEONS, 3)["at"] < 0.6, "within a moment")
    game.progress(DUNGEONS, 2, 0)
    d = game.state(DUNGEONS, 3)
    check(d["unlocking"] and d["count"].startswith(("5 / 8", "6 / 8")), "unlocked while its count goes up: it goes on to unlock (%s)" % d["count"])
    game.run(0.2)
    game.progress(DUNGEONS, 1, 0)
    check(game.state(DUNGEONS, 3)["after"].startswith("9 / 8"), "with the newest numbers: %s" % game.state(DUNGEONS, 3)["after"])
    game.run(4)
    check(game.state(DUNGEONS, 3)["shown"] == 9, "all of it counted as shown")
    at_rest(game, "progress while open")
    clean(game, "progress while open")
    # more of it on a slot that stays locked: on from the count on the screen
    game = Game()
    game.open(1)
    game.progress(DUNGEONS, 1, 0.5)
    was = game.state(DUNGEONS, 3)
    game.progress(DUNGEONS, 1, 0)
    d = game.state(DUNGEONS, 3)
    check(d["playing"] and not d["unlocking"] and d["progress"][:5] == was["progress"][:5] == "6 / 8",
          "a second run on the way goes on from there: %s, %s" % (was["progress"], d["progress"]))
    check(d["at"] < 0 and d["shown"] == 6, "as a change of its own")
    game.run(3)
    check(game.state(DUNGEONS, 3)["progress"].startswith("7 / 8") and game.state(DUNGEONS, 3)["shown"] == 7, "to the last")
    at_rest(game, "two runs while open")
    clean(game, "two runs while open")

    # --- pointed at while it unlocks: its tooltip only; the case opens once it's done
    game = Game()
    game.open(1).close().progress(RAID, 1).open(0.5)
    game.do("Hit = WeeklyRewardsFrame:GetActivityFrame(3, 3).bgvHit W.Point(Hit)").run(1)
    check(game.state(RAID, 3)["unlocking"] and game.state(RAID, 3)["phase"] == "closed", "no case opens over the unlock")
    check(game.get("GameTooltip:IsShown()"), "the tooltip shows")
    game.run(3)
    check(game.state(RAID, 3)["phase"] not in ("closed", "none"), "it opens after")
    game.do("W.Point(nil)").run(4)
    at_rest(game, "after pointing")
    # the settings are changed while something plays
    game.close().progress(WORLD, 1).open(1)
    game.do("BetterGreatVaultDB.disableAnimations = true W.BGV.UI.RefreshOpenFrame()")
    check(game.playing() == 0 and game.state(WORLD, 2)["shown"] == 4, "animations off: it ends there, as shown")
    game.do("BetterGreatVaultDB.disableAnimations = false W.BGV.UI.RefreshOpenFrame()").run(1)
    at_rest(game, "animations off and on")
    clean(game, "pointing and settings")

    # --- switched off
    for setting in ("disableAnimations = true", "playChanges = false"):
        game = Game("BetterGreatVaultCharDB = { %s }" % setting)
        game.open(1).close().progress(RAID, 1).progress(DUNGEONS, 1).open()
        check(game.playing() == 0 and game.state(RAID, 3)["shown"] == 6 and game.state(DUNGEONS, 3)["shown"] == 6,
              setting + ": nothing plays, and it won't later")
        game.run(1)
        at_rest(game, setting)
        clean(game, setting)

    # turned off and on while the vault is open: what plays ends
    game = Game()
    game.do("BetterGreatVault_OnBinding('settings')").run(0.5).do("""SettingsPanel:Hide()
        function Option(label, frame)
            for _, child in ipairs((frame or W.settingsPage).__children or {}) do
                if child.label and child.label.GetText and child.label:GetText() == label then return W.Click(child) end
                Option(label, child)
            end
        end""")
    game.open(1).close().progress(DUNGEONS, 1).open(0.3)
    check(game.playing() == 1, "a change plays")
    game.do("Option('Play what changed')")
    check(game.playing() == 0 and game.state(DUNGEONS, 3)["shown"] == 6, "Play what changed off: it ends there, as shown")
    game.do("Option('Play what changed')").run(1)
    at_rest(game, "Play what changed off and on")
    clean(game, "Play what changed off and on")

    # --- a new week starts from nothing; one with rewards still to collect waits until its own window
    game = Game()
    game.open(1).close()
    game.do("W.TurnWeek() EJModel.Fire('WEEKLY_REWARDS_UPDATE')").run(3)
    check(not list(game.get("W.BGV.Characters.Week().shown").items()), "a new week has shown nothing")
    game.do("W.week.interacting = false").progress(DUNGEONS, 1)
    game.open(1)
    check(game.get("WeeklyRewardsFrame.Overlay ~= nil and WeeklyRewardsFrame.Overlay:IsShown()"), "rewards wait: Blizzard's box is up")
    check(game.playing() == 0 and game.state(DUNGEONS, 1)["shown"] == -1, "nothing plays under it, nor counts as shown")
    game.close()
    game.do("W.week.interacting = true W.RollRewards(false) EJModel.Fire('WEEKLY_REWARDS_UPDATE')").run(2)
    game.open()
    check(game.state(DUNGEONS, 1)["unlocking"], "collected: the new week's first slot unlocks")
    check(game.state(DUNGEONS, 1)["count"].startswith("0 / 1"), "from nothing")
    game.run(5)
    at_rest(game, "a new week")
    clean(game, "a new week")

    # --- all nine: after the last unlock the lights run down the frame, once a week
    game = Game()
    game.open(1).close()
    game.do("AlmostAll()").run(2).open(6)
    check(not game.get("Lights()") and not game.get("Lit()"), "eight of nine: no lights")
    at_rest(game, "eight of nine")
    game.close().progress(WORLD, 1).open(2)
    check(game.playing() == 1 and not game.get("Lights()"), "the ninth unlocks first")
    game.run(1.4)
    check(game.playing() == 0 and game.get("Lights()") and game.running() == 1, "then the lights run")
    check(not game.get("Lit()"), "not counted before they're through")
    game.close(0)
    check(not game.get("Lights()") and game.running() == 0, "closing the window stops them")
    game.run(1).open(0.2)
    check(not game.get("Lights()"), "they give the window a moment")
    game.run(0.6)
    check(game.playing() == 0 and game.get("Lights()"), "and play the next time, without the unlock")
    game.do("W.Point(WeeklyRewardsFrame:GetActivityFrame(3, 1).bgvHit)").run(1)
    check(game.state(RAID, 1)["phase"] not in ("closed", "none"), "a slot opens as ever while they run")
    game.do("W.Point(nil)").run(5)
    check(not game.get("Lights()") and game.get("Lit()"), "then they've been seen")
    at_rest(game, "all nine")
    regions = game.get("W.regions")
    game.close().open(4)
    check(not game.get("Lights()") and game.get("W.regions") == regions, "once a week, and nothing is made again")
    game.close().progress(WORLD, 1).open(4)
    check(not game.get("Lights()"), "nor for more runs after")
    game.close().do("W.TurnWeek() W.RollRewards(false) EJModel.Fire('WEEKLY_REWARDS_UPDATE')").run(3)
    check(not game.get("Lit()"), "the next week starts over")
    clean(game, "all nine")

    # the window open as the ninth comes in; then a week seen complete by a new version of the addon
    game = Game()
    game.do("AlmostAll()").run(2).open(1)
    game.progress(WORLD, 1, 3.4)
    check(game.get("Lights()"), "the ninth unlocks with the window open: the lights follow")
    game.run(5)
    at_rest(game, "all nine, live")
    clean(game, "all nine, live")
    game = Game()
    game.do("AlmostAll() W.Progress(6, 1)").run(2).open(4)
    check(game.get("Lit()") and not game.get("Lights()"), "complete before the addon kept count: no lights")
    for setting in ("disableAnimations = true", "playChanges = false"):
        game = Game("BetterGreatVaultCharDB = { %s }" % setting)
        game.open(1).close().do("AlmostAll() W.Progress(6, 1)").run(2).open(4)
        check(game.get("Lit()") and not game.get("Lights()"), setting + ": no lights, nor later")
        at_rest(game, "all nine, " + setting)
        clean(game, "all nine, " + setting)
    game = Game()
    game.open(1).close().do("AlmostAll() W.Progress(6, 1)").run(2).open(0.2)
    check(game.playing() == 4, "four unlock together")
    game.run(1.3)
    game.do("BetterGreatVaultDB.disableAnimations = true W.BGV.UI.RefreshOpenFrame()").run(0.5)
    check(game.playing() == 0 and game.get("Lit()") and game.running() == 0, "animations off on the way: all of it counts as shown")

    # --- /bgv replay: the week again, with the lights for a look, once
    game = Game()
    game.open(1).close()
    game.do("W.Slash('replay')").open(0.2)
    check(game.playing() == 9, "replayed at the next opening: all nine")
    check(game.state(RAID, 1)["count"].startswith("0 / 2"), "from the start of the week")
    game.run(3)
    game.run(1.5)
    check(game.playing() == 0 and game.get("Lights()"), "the lights too, with slots still locked")
    game.run(4)
    check(not game.get("Lights()") and not game.get("Lit()"), "which don't count as the week's own")
    at_rest(game, "a replay")
    game.close().open(2)
    check(game.playing() == 0 and not game.get("Lights()"), "once")
    game.do("W.Slash('replay')").run(0.2)
    check(game.playing() == 9, "with the window open: at once")
    game.do("W.Slash('replay')").run(0.2)
    check(game.playing() == 9 and game.running() == 1, "and again on the way")
    game.run(9)
    at_rest(game, "two replays")
    clean(game, "a replay")
    game = Game("BetterGreatVaultCharDB = { playChanges = false }")
    game.do("W.Slash('replay')").open(1)
    check(game.playing() == 0 and not game.get("Lights()"), "not with the option off")
    game.do("BetterGreatVaultDB.playChanges = true").close().open(1)
    check(game.playing() == 0 and not game.get("Lights()"), "nor later")
    clean(game, "a replay switched off")

    # --- an error in it ends it, once
    game = Game()
    game.open(1).close().progress(RAID, 1)
    game.do("local kit = W.BGV.Case.kit W.BGV.UI.LayCaptionWas = W.BGV.UI.LayCaption").open(0.6)
    game.do("WeeklyRewardsFrame:GetActivityFrame(3, 3).bgvUnlock.lock.body.SetSize = function() error('broken') end").run(3)
    caught = game.faults()
    check(len(caught) == 1 and "broken" in caught[0] and caught[0].startswith("caught 1x"), "an error is noted once: %s" % caught)
    at_rest(game, "after an error")
    # one that can't start: noted once, the slot as it is now, and the others play
    game = Game()
    game.open(1).close().progress(RAID, 1).progress(DUNGEONS, 1)
    game.do("""local SkinCard = W.BGV.UI.SkinCard
    W.BGV.UI.SkinCard = function(slot)
        if slot == WeeklyRewardsFrame:GetActivityFrame(3, 3) then error("no card") end
        return SkinCard(slot)
    end""").open()
    s = game.state(RAID, 3)
    check(not s["playing"] and s["shown"] == 6 and s["gates"] and s["text"] and not s["over"], "one that can't start leaves its slot as it is now")
    check(game.state(DUNGEONS, 3)["playing"], "and the others play")
    game.run(3)
    caught = game.faults()
    check(len(caught) == 1 and "no card" in caught[0] and caught[0].startswith("caught 1x"), "noted once: %s" % caught)
    at_rest(game, "after one that couldn't start")
    game = Game()
    game.open(1).close().do("AlmostAll() W.Progress(6, 1)").run(2).open(4)
    game.do("""for _, child in ipairs(WeeklyRewardsFrame.__children) do
        if child.__owner == "addon" and #(child.__regions or {}) > 30 then
            for _, region in ipairs(child.__regions) do region.SetAlpha = function() error("broken lights") end end
        end
    end""").run(2)
    caught = game.faults()
    check(len(caught) == 1 and caught[0].startswith("caught 1x") and "broken lights" in caught[0], "an error in the lights is noted once: %s" % caught)
    check(not game.get("Lights()") and game.running() == 0, "and ends them")

    # --- as other addons leave the window: they may come before the addon or after it
    for skin in ("elvui", "ndui", "gw2", "ellesmere"):
        for first in (True, False):
            where = "%s %s" % (skin, "before" if first else "after")
            game = Game(skin=skin, first=first)
            own = skin in ("gw2", "ellesmere") # a card of its own, a plain square
            game.open(1)
            check(own == (game.state(RAID, 1)["skin"] == 0) and own == (game.state(RAID, 3)["skin"] == 1), where + ": a card of its own, or Blizzard's")
            at_rest(game, where)
            game.close().progress(RAID, 1).progress(DUNGEONS, 1).open()
            for wait in (0, 0.5, 1):
                if wait:
                    game.run(wait)
                s, d = game.state(RAID, 3), game.state(DUNGEONS, 3)
                check(s["unlocking"] and s["card"] != own and s["copy"] == own and s["skin"] <= 0,
                      where + ": a slot unlocks on Blizzard's locked card, or on one like the skin's, which itself is away")
                check((s["padlock"] > 0) == (own and not s["lock"]), where + ": the skin's padlock goes as the addon's lock takes over")
                check(d["light"] == ((SQUARE if own else CUT) if wait else "") and d["skin"] in (-1, 1),
                      where + ": the light has the shape of the card: " + d["light"])
            check(game.state(RAID, 3)["lock"], where + ": the lock turns")
            game.run(0.9)
            check(game.state(RAID, 3)["light"] == CUT, where + ": the line round the open card has the gates' shape")
            game.run(2)
            at_rest(game, where + ", after an unlock")
            game.close().do("W.Progress(1, 2) W.Progress(6, 5)").run(2).open(4.2)
            check(game.get("Lights()"), where + ": the lights run, all nine unlocked")
            game.run(5)
            at_rest(game, where + ", all nine")
            game.close().do("W.TurnWeek() W.RollRewards(false) EJModel.Fire('WEEKLY_REWARDS_UPDATE') W.Slash('replay')").run(2).open(2.5)
            s = game.state(RAID, 1)
            check(game.get("Lights()") and s["light"] == (SQUARE if own else CUT) and s["lit"] == 1,
                  where + ": a replay lights up locked rows all round, in the shape of their cards: %s" % s["light"])
            game.run(4)
            at_rest(game, where + ", a replay")
            clean(game, where)

    print("changes: %d checks" % passed[0])
    print("%d FAILED" % len(fails) if fails else "changes checks passed")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
