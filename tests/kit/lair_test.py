"""Lairs and one-boss raids in the vault's raid row, through the addon's real snapshot (GreatVault.lua)
and lists (Rewards.lua) on the Encounter Journal model (tests/ej_model.lua).

Their Mythic is a difficulty of its own, "flexible Mythic" (233), and a lair's easiest is World (250). The
game gives those numbers for a kill and for a slot, and they behave as Mythic (16) and Raid Finder (17):
Blizzard's own rule for its journal. So a lair boss killed on Mythic counts as a Mythic kill, its loot is in a
Mythic slot's pool, its level is the season's Myth 6/6 (never the raid's end boss ceiling, which a lair doesn't
give), and it's shown as "Mythic"."""
import os
import sys
from pathlib import Path

TESTS = Path(os.environ.get("BGV_ROOT", os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")))) / "tests"
sys.path.insert(0, str(TESTS))
os.chdir(TESTS.parent)
import scenarios  # noqa: E402

LAIR, FLEX, WORLD = 1401, 233, 250
fails = 0


def check(ok, message):
    global fails
    if not ok:
        fails += 1
        print("LAIR FAIL:", message)


def vault(kills, lair_kill, slots, api=True, diffs=(14, 15, FLEX, WORLD), link_level=344):
    """A week with those raid kills (one difficulty per boss) and that lair kill, and the vault's raid slots:
    (index, level as the game gives it, threshold). Returns the run and the addon's own slots."""
    run = scenarios.Run(False)
    run.H.RAID_KILLS = run.lua.table_from(kills)
    run.M.AddLair(LAIR, "Tide Grotto", run.lua.table_from(diffs), lair_kill)
    if not api:  # a client without the lookup: the addon's own table
        run.lua.execute("GetBaseDifficultyID, C_EncounterJournal.GetBaseDifficultyID = nil, nil")
    run.boot()
    run.lua.execute("""
        local rows = {}
        for _, slot in ipairs(...) do
            rows[#rows + 1] = { type = 3, index = slot[1], level = slot[2], activityTierID = 0, progress = 6, threshold = slot[3], id = 2000 + slot[1] }
        end
        EJModel.weekly.activities = rows
        -- the vault's example reward: Blizzard's link always shows the season's ceiling for Mythic
        local link = "|cffa335ee|Hitem:270167::::::::90:102:::::|h[Example]|h|r"
        C_WeeklyRewards.GetExampleRewardItemHyperlinks = function() return link end
        C_Item.GetDetailedItemLevelInfo = function() return %d end
        Harness.LoadFile("GreatVault.lua")
    """ % link_level, run.lua.table_from([run.lua.table_from(slot) for slot in slots]))
    snapshot = run.H.BGV.GreatVault.GetSnapshot()
    return run, {snapshot[k].index: snapshot[k] for k in sorted(snapshot.keys())}


def items(run, slot):
    rewards = run.H.BGV.Rewards
    entries, pending = None, True
    for _ in range(300):
        entries, pending = rewards.ItemsForSlot(slot)
        if not pending:
            break
        run.M.Run(0.1)
    check(not pending, "the slot's list settles")
    return {entries[k].itemID: entries[k] for k in sorted(entries.keys())}


def lair_loot(run):
    boss = run.M.bosses[run.M.instances[LAIR].bosses[1]]
    model = run.M["items"]
    return {model[boss.loot[k]].name: boss.loot[k] for k in boss.loot.keys()}


# Two Mythic kills, the raid's first boss and the lair's: the second slot's level can be the lair's own 233
for api in (True, False):
    for level in (16, FLEX):
        case = "Mythic raid boss and flexible Mythic lair, slot at %d%s" % (level, "" if api else ", no lookup")
        run, slots = vault([16, 0, 0, 0, 0, 0, 0, 0], FLEX, [(1, level, 2)], api=api)
        slot = slots[1]
        check(slot.level == 16, "%s: the slot is a Mythic one: %s" % (case, slot.level))
        check(slot.qualifier == "Mythic", "%s: it says Mythic: %s" % (case, slot.qualifier))
        check(slot.itemLevel == 334, "%s: Myth 6/6, no end boss killed: %s" % (case, slot.itemLevel))
        check(slot.killSummary == "Mythic x2", "%s: the kills: %s" % (case, slot.killSummary))
        got, loot = items(run, slot), lair_loot(run)
        for name in ("Tide Grotto Band", "Tide Grotto Int Leather", "Tide Grotto Mythic Choker"):
            entry = got.get(loot[name])
            check(entry is not None, "%s: %s is in the pool" % (case, name))
            check(entry is None or entry.itemLevel == 334, "%s: %s at 334: %s" % (case, name, entry and entry.itemLevel))
        bosses = {run.M.BossOf(run.raid, b): b for b in range(1, 9)}
        others = {bosses[e.encounterID] for e in got.values() if e.encounterID in bosses}
        check(others == {1}, "%s: of the raid, only the boss killed: %s" % (case, sorted(others)))

# The raid's last boss on Mythic too: its loot at the ceiling, the lair's still at Myth 6/6
run, slots = vault([16] * 8, FLEX, [(1, FLEX, 2)])
got, loot = items(run, slots[1]), lair_loot(run)
check(slots[1].itemLevel == 344, "the last boss killed on Mythic: the slot can give 344: %s" % slots[1].itemLevel)
check(got[loot["Tide Grotto Band"]].itemLevel == 334, "the lair's loot stays at 334: %s" % got[loot["Tide Grotto Band"]].itemLevel)
last = [e.itemLevel for e in got.values() if e.encounterID == run.raid_boss(8)]
check(last and set(last) == {344}, "the last boss's loot at 344: %s" % last)

# A lair killed on World: a Raid Finder kill, shown under its own name; not in a Heroic slot's pool
run, slots = vault([15, 15, 0, 0, 0, 0, 0, 0], WORLD, [(1, 15, 2), (2, WORLD, 4)], link_level=311)
check(slots[2].level == 17 and slots[2].qualifier == "World", "a World slot: %s, %s" % (slots[2].level, slots[2].qualifier))
check(slots[1].killSummary == "Heroic x2, World x1", "its kills: %s" % slots[1].killSummary)
loot = set(lair_loot(run).values())
check(not loot & set(items(run, slots[1])), "a World kill isn't in a Heroic slot's pool")
check(loot & set(items(run, slots[2])), "it is in the lowest slot's")

# The next step counts a flexible Mythic kill as Mythic, and as Heroic or higher
run, slots = vault([16, 15, 15, 0, 0, 0, 0, 0], FLEX, [(1, 16, 2), (2, 15, 4)], link_level=311)
slots[2].upgrade = run.lua.table_from({"nextLevel": 16, "itemLevel": 334})
step = run.H.BGV.GreatVault.NextStep(run.lua.table_from([slots[2]]))
check(step is not None and step.need == 2, "4 Mythic kills raise the slot, 2 are done: %s more" % (step and step.need))
slots[2].upgrade = run.lua.table_from({"nextLevel": FLEX, "itemLevel": 334})
step = run.H.BGV.GreatVault.NextStep(run.lua.table_from([slots[2]]))
check(step is not None and step.need == 2 and step.what == "Mythic", "the same when the game names it 233: %s" % (step and step.what))

# The loot database at Mythic lists the lair's loot, at Myth 6/6
run, _ = vault([0] * 8, 0, [(1, 16, 2)])
rewards = run.H.BGV.Rewards
rows, pending = None, True
for _ in range(300):
    rows, pending = rewards.DatabaseItems("raid", 16, 11, 102)
    if not pending:
        break
    run.M.Run(0.1)
db = {rows[k].itemID: rows[k] for k in rows.keys()}
for name, item in lair_loot(run).items():
    check(item in db and db[item].itemLevel == 334, "the loot database at Mythic: %s: %s" % (name, item in db and db[item].itemLevel))

errors = run.H.BGV.errors
check(len(list(errors.keys())) == 0, "no errors caught")
print("lair checks passed" if fails == 0 else "%d lair checks failed" % fails)
sys.exit(1 if fails else 0)
