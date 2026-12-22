"""Raids in the popup's "Next step": what a raid slot's next difficulty gives, as the vault's own tooltip
reads it (the second example item), through the addon's real snapshot on the Encounter Journal model.

The item level is the game's, with the season's Mythic rule (Myth 6/6, the ceiling only with one of the raid's
last two bosses killed on Mythic); no level, no step."""
import os
import sys
from pathlib import Path

TESTS = Path(os.environ.get("BGV_ROOT", os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")))) / "tests"
sys.path.insert(0, str(TESTS))
os.chdir(TESTS.parent)
import scenarios  # noqa: E402

fails = 0


def check(ok, message):
    global fails
    if not ok:
        fails += 1
        print("RAID STEP FAIL:", message)


# The game's answers: a slot's example item by its level, and the next difficulty's beside it. Mythic's
# link always shows the ceiling, 344.
SETUP = """
    local slots, nextLinks = ...
    local LEVEL = { [17] = 285, [250] = 285, [14] = 298, [15] = 311, [16] = 344, [233] = 344 }
    local AFTER = { [17] = 14, [14] = 15, [15] = 16 }
    local rows, byID = {}, {}
    for _, slot in ipairs(slots) do
        local row = { type = 3, index = slot[1], level = slot[2], activityTierID = 0, progress = slot[4], threshold = slot[3], id = 2000 + slot[1] }
        rows[#rows + 1] = row
        byID[row.id] = row
    end
    EJModel.weekly.activities = rows
    local function Link(level)
        return level and "|cffa335ee|Hitem:270167::::::::90:102::" .. level .. ":::|h[Example]|h|r" or nil
    end
    LOADING = false
    WAITING = {}
    C_WeeklyRewards.GetExampleRewardItemHyperlinks = function(id)
        local row = byID[id]
        local after = row and LEVEL[AFTER[row.level]]
        if row and nextLinks and nextLinks[row.level] ~= nil then
            after = nextLinks[row.level]
        end
        return row and Link(LEVEL[row.level]), Link(after)
    end
    C_Item.GetDetailedItemLevelInfo = function(link)
        if LOADING then
            return nil
        end
        return type(link) == "string" and tonumber(link:match("::(%d+):::|h")) or nil
    end
    Item = { CreateFromItemLink = function(_, link)
        return {
            IsItemDataCached = function() return not LOADING end,
            ContinueOnLoad = function(_, fn) WAITING[#WAITING + 1] = fn end,
        }
    end }
    Harness.LoadFile("GreatVault.lua")
"""


def vault(kills, slots, next_links=None):
    """A week with those raid kills (one difficulty per boss) and the vault's raid slots: (index, level,
    threshold, progress). Returns the run and the addon's own slots."""
    run = scenarios.Run(False)
    run.H.RAID_KILLS = run.lua.table_from(kills)
    run.boot()
    run.lua.execute(SETUP, run.lua.table_from([run.lua.table_from(slot) for slot in slots]),
                    next_links and run.lua.table_from(next_links))
    snapshot = run.H.BGV.GreatVault.GetSnapshot()
    return run, {snapshot[k].index: snapshot[k] for k in sorted(snapshot.keys())}


def step_text(run, ready=None):
    addon = run.H.BGV.GreatVault
    step = addon.NextStep(addon.GetSnapshot(), ready)
    if step is None:
        return None
    return " | ".join(addon.NextStepText(step))


# Three Heroic kills and a Normal one, all six slots' worth done: the second slot is a Normal one
run, slots = vault([15, 15, 15, 14, 14, 14, 0, 0], [(1, 15, 2, 6), (2, 14, 4, 6), (3, 14, 6, 6)])
up = run.H.BGV.GreatVault.Upgrade(slots[2])
check(up is not None and (up.nextLevel, up.itemLevel) == (15, 311), "a Normal slot rises to Heroic's level: %s" % (up and (up.nextLevel, up.itemLevel),))
up = run.H.BGV.GreatVault.Upgrade(slots[1])
check(up is not None and (up.nextLevel, up.itemLevel) == (16, 334), "a Heroic slot to Mythic's 6/6, not the link's ceiling: %s" % (up and (up.nextLevel, up.itemLevel),))
check(step_text(run) == "Heroic or higher x1 | Raids, slot 2, rises to 311 item level", "one more Heroic boss: %s" % step_text(run))

# All on Heroic: two on Mythic raise the first slot
run, slots = vault([15] * 6 + [0, 0], [(1, 15, 2, 6), (2, 15, 4, 6), (3, 15, 6, 6)])
check(step_text(run) == "Mythic x2 | Raids, slot 1, rises to 334 item level", "two Mythic bosses: %s" % step_text(run))

# One of the raid's last two bosses killed on Mythic: a Mythic slot can give the ceiling
run, slots = vault([15, 15, 15, 15, 0, 0, 0, 16], [(1, 15, 2, 5), (2, 15, 4, 5), (3, 0, 6, 5)])
up = run.H.BGV.GreatVault.Upgrade(slots[1])
check(up is not None and up.itemLevel == 344, "with an end boss on Mythic, the ceiling: %s" % (up and up.itemLevel))
check(run.H.BGV.GreatVault.Upgrade(slots[3]) is None, "a locked slot has no next reward")
check(step_text(run) == "Raid Bosses x1 | Raids, slot 3, unlocks", "as many to unlock as to raise: the unlock: %s" % step_text(run))

# The top, and the difficulties the vault's own tooltip names no next one for
for level in (16, 233, 250):
    run, slots = vault([16] * 8, [(1, level, 2, 8)], {level: 344})
    check(run.H.BGV.GreatVault.Upgrade(slots[1]) is None, "difficulty %d: no next reward" % level)
    check(step_text(run) is None, "difficulty %d: no step: %s" % (level, step_text(run)))

# No second item: nothing higher
run, slots = vault([15] * 8, [(1, 15, 2, 8)], {15: False})
check(run.H.BGV.GreatVault.Upgrade(slots[1]) is None and step_text(run) is None, "no second item: no step")

# The item is still loading: no step, no guess; its level joins once it's in, and the wait is set up once
run, slots = vault([15] * 8, [(1, 15, 2, 8)])
run.lua.globals().LOADING = True
run.H.BGV.GreatVault.Invalidate()
calls = []
ready = lambda *_: calls.append(1)  # noqa: E731
check(step_text(run) is None, "loading: no step yet")
waiting = len(run.lua.globals().WAITING)
check(step_text(run, ready) is None and step_text(run, ready) is None, "loading: still no step")
check(len(run.lua.globals().WAITING) == waiting + 1, "asked twice, waited for once: %s" % (len(run.lua.globals().WAITING) - waiting))
run.lua.globals().LOADING = False
run.lua.execute("for _, fn in ipairs(WAITING) do fn() end")
check(len(calls) == 1, "told once it's in: %d" % len(calls))
check(step_text(run) == "Mythic x2 | Raids, slot 1, rises to 334 item level", "then the step is there: %s" % step_text(run))

# A slot's bosses, in whatever order the game names them: by raid, the killed ones first, then in the raid's order
run, slots = vault([15] * 8, [(1, 15, 2, 8)])
run.lua.execute("""C_WeeklyRewards.GetActivityEncounterInfo = function()
    return {
        { encounterID = 4, instanceID = 20, bestDifficulty = 0, uiOrder = 1 },
        { encounterID = 3, instanceID = 10, bestDifficulty = 0, uiOrder = 1 },
        { encounterID = 2, instanceID = 10, bestDifficulty = 15, uiOrder = 3 },
        { encounterID = 5, instanceID = 20, bestDifficulty = 14, uiOrder = 2 },
        { encounterID = 1, instanceID = 10, bestDifficulty = 16, uiOrder = 2 },
    }
end""")
rows = run.H.BGV.GreatVault.RaidRows(3, 1)
check([rows[k].activityEncounterID for k in sorted(rows.keys())] == [1, 2, 3, 5, 4],
      "the bosses in order: %s" % [rows[k].activityEncounterID for k in sorted(rows.keys())])

# A game without the function, or one that fails or hides its answer: no step, no error
for broken in ("nil", "function() error('x') end", "function() return nil end", "function() return {}, {} end"):
    run, slots = vault([15] * 8, [(1, 15, 2, 8)])
    run.lua.execute("C_WeeklyRewards.GetExampleRewardItemHyperlinks = " + broken)
    run.H.BGV.GreatVault.Invalidate()
    check(step_text(run) is None, "broken lookup (%s): no step" % broken)

errors = run.H.BGV.errors
check(len(list(errors.keys())) == 0, "no errors caught")
print("raid step checks passed" if fails == 0 else "%d raid step checks failed" % fails)
sys.exit(1 if fails else 0)
