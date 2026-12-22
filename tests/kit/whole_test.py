"""The whole addon in one game (whole.lua): every file in the TOC's order, an evening's play, then the
same with parts of the game broken. Fails on any error a player would see.

python whole_test.py               the evening, and nothing left running after it
python whole_test.py --costs       what parts of an evening cost, in the addon's Lua instructions
python whole_test.py --faults      the evening again and again, each time with one game function the
                                   addon calls missing, failing, silent, empty or answering secret
                                   values (a few minutes); --only NAME[:HOW] for one of them
"""
import collections
import concurrent.futures
import os
import re
import subprocess
import sys

from lupa.lua51 import LuaRuntime

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.environ.get("BGV_ROOT", os.path.abspath(os.path.join(HERE, "..", "..")))
TESTS = os.path.dirname(HERE)


def read(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def toc_files(toc=None):
    lines = [line.strip() for line in (toc or read(os.path.join(ROOT, "BetterGreatVault.toc"))).splitlines()]
    return "\n".join(line.replace("\\", "/") for line in lines if line and not line.startswith("#"))


def new_files():
    """The addon's files that came after each release, by its git tag: {files: [tags]}."""
    def git(*command):
        done = subprocess.run(["git", "-C", HERE, *command], capture_output=True, text=True, encoding="utf-8")
        return done.stdout if done.returncode == 0 else ""

    found = {}
    for tag in git("tag").split():
        then = toc_files(git("show", tag + ":BetterGreatVault.toc") or "#").split("\n")
        found.setdefault(tuple(f for f in toc_files().split("\n") if f not in then), []).append(tag)
    return {files: tags for files, tags in found.items() if files}


def game():
    os.chdir(ROOT)
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(read(os.path.join(TESTS, "ej_model.lua")))
    lua.execute(read(os.path.join(HERE, "whole.lua")))
    return lua


def errors(lua):
    """Each different error a script raised: its message's first line, how often, and the first trace."""
    found = collections.OrderedDict()
    for entry in lua.eval("EJModel.errors").values():
        text = entry["message"]
        first = text.splitlines()[0]
        count, trace = found.get(first, (0, "[%s] %s" % (entry["owner"], text)))
        found[first] = (count + 1, trace)
    return found


def evening(break_name=None, how=None):
    lua = game()
    if break_name and not lua.eval("W.Break")(break_name, how):
        return None
    lua.eval("W.Load")(toc_files())
    lua.eval("W.Session")()
    return lua


def fault(job):
    name, how, caught = job
    global CAUGHT
    CAUGHT = caught
    try:
        lua = evening(name, how)
    except Exception as err:  # the harness itself failed: worth seeing
        return name, how, {"harness: " + str(err).splitlines()[0]: (1, str(err)[:1500])}
    if lua is None:
        return name, how, None
    seen = dict(errors(lua))
    if CAUGHT:
        for caught in lua.eval("W.BGV.errors").values():
            seen["(caught) %s" % caught["message"]] = (caught["count"], "")
    return name, how, seen


# --caught: list the errors the addon caught too (a feature that didn't work, unseen by the player)
CAUGHT = "--caught" in sys.argv
HOWS = ("missing", "fails", "silent", "empty", "secret")
# What there's no game without: nothing to learn from breaking these.
# The stopwatch, the language and the fonts answer what they always do.
SKIP = {"debugprofilestop", "GetLocale", "CreateFontFamily", "CreateFrame", "UIParent", "Minimap", "DEFAULT_CHAT_FRAME", "SlashCmdList", "hooksecurefunc", "GameTooltip",
        "Item", "issecretvalue", "WeeklyRewardsFrame", "EncounterJournal", "SettingsPanel", "UISpecialFrames"}


def used_functions():
    """The game's functions and tables the addon asks for, from its bytecode and source."""
    argv, sys.argv = sys.argv, ["compat_check.py"]
    sys.path.insert(0, HERE)
    import compat_check
    sys.argv = argv
    addon = compat_check.Addon()
    names = {n for n in addon.globals if n not in compat_check.OWN and n not in compat_check.LUA and n != "Enum"} - SKIP
    names |= {space + "." + field for space, field, _ in addon.fields if space in names}
    return sorted(names)


def faults(only):
    """Runs the evening with one thing broken at a time. Returns {error: [(name, how, count, trace)]}."""
    jobs = [(name, how) for name in used_functions() for how in HOWS]
    if only:
        name, _, how = only.partition(":")
        jobs = [(n, h) for n, h in jobs if name in (n, "*") and (not how or h == how)]
    found, ran, skipped = {}, 0, 0
    with concurrent.futures.ProcessPoolExecutor(max_workers=max(2, (os.cpu_count() or 4) - 2)) as pool:
        for name, how, seen in pool.map(fault, [(*job, CAUGHT) for job in jobs], chunksize=4):
            if seen is None:
                skipped += 1
                continue
            ran += 1
            for first, (count, trace) in seen.items():
                found.setdefault(first, []).append((name, how, count, trace))
    print("evenings with something broken: %d (%d combinations don't apply)" % (ran, skipped))
    return found


def main():
    args = sys.argv[1:]
    fails = []
    if "--faults" in args:
        found = faults(args[args.index("--only") + 1] if "--only" in args else None)
        for first, cases in sorted(found.items(), key=lambda item: -max(c[2] for c in item[1])):
            print("\nx%d  %s" % (max(c[2] for c in cases), first))
            print("     when: " + ", ".join("%s %s (x%d)" % c[:3] for c in cases[:8]) + (" ..." if len(cases) > 8 else ""))
            if "-v" in args:
                print("\n".join("     | " + line for line in cases[0][3].splitlines()[1:12]))
        print("\n%d different errors" % len(found))
        return 1 if found else 0

    def check(ok, message):
        if not ok:
            fails.append(message)
            print("WHOLE FAIL: " + message)

    if "--costs" in args:
        lua = game()
        lua.eval("W.Load")(toc_files())
        for cost in lua.eval("W.Costs()").values():
            print("%-48s %10.0f %s" % (cost["name"], cost["work"], cost["unit"]))
        return 1 if errors(lua) else 0
    lua = game()
    lua.eval("W.Load")(toc_files())
    lua.eval("W.Session")()
    for first, (count, trace) in errors(lua).items():
        check(False, "x%d %s\n%s" % (count, first, "\n".join(trace.splitlines()[:9])))
    for caught in lua.eval("W.BGV.errors").values():
        check(False, "an error the addon caught: %s: %s (x%d)" % (caught["label"], caught["message"], caught["count"]))
    print("frames made: %d, textures and texts: %d" % (lua.eval("W.created"), lua.eval("W.regions")))
    check(lua.eval("W.calls.Turn") == 1, "one slot unlocked: the minimap button's handle turned %d times" % lua.eval("W.calls.Turn"))
    for name, seen in lua.eval("W.rows").items():
        print("the loot %s's rows: %d lines, the last in place %.2f s after the first came" % (name, seen["lines"], seen["time"]))
        check(seen["lines"] > 5 and 0 < seen["time"] < 2, "the loot %s's rows slide in" % name)
        check(seen["back"] == 0 and seen["away"] == 0, "the loot %s's rows: %d went back, %d never arrived" % (name, seen["back"], seen["away"]))
    seen = lua.eval("W.characters")
    print("the characters page: %d others, %d menus, %d tooltips" % (seen["others"], seen["menus"], seen["tooltips"]))
    check(seen["mine"] and seen["others"] == 6, "the characters page lists this character and six others, not the one below the maximum level: %s, %s" % (seen["mine"], seen["others"]))
    check(seen["menus"] == seen["tooltips"] == seen["others"] + 1, "each with a tooltip and a menu: %d, %d" % (seen["tooltips"], seen["menus"]))
    check(seen["left"] == 5 and lua.eval("BetterGreatVaultAccountDB.characters")[seen["removed"]] is None, "one removed from the list: %s left" % seen["left"])
    check(seen["untracked"] and seen["tracked"], "this character untracked, then tracked again")
    kept = lua.eval("BetterGreatVaultAccountDB.characters[UnitGUID('player')]")
    check(kept is not None and len(list(kept["slots"].values())) == 9, "this character saved for the others, with its nine slots")
    running = list(lua.eval("W.Running()").values())
    check(not running, "still running every frame with everything closed: " + ", ".join(running))
    work = lua.eval("W.Measure(EJModel.Run, 10)")
    check(work == 0, "with everything closed the addon did %d instructions in 10 seconds" % work)

    # the vault's slots come row by row, whatever order the game lists them in
    lua = game()
    lua.eval("W.Load")(toc_files())
    lua.execute("""W.Login() EJModel.Run(6)
        table.sort(EJModel.weekly.activities, function(a, b) return a.type * a.index > b.type * b.index end)
        EJModel.Fire('WEEKLY_REWARDS_UPDATE')""")
    order = [(slot["type"], slot["index"]) for slot in lua.eval("W.BGV.GreatVault.GetSnapshot()").values()]
    check(order == [(row, index) for row in (3, 1, 6) for index in (1, 2, 3)], "the vault's slots in order: %s" % order)

    # the addon updated while the game runs, then only a reload: the game doesn't load the files that are
    # new since that release. The addon says so, once and whenever it's asked for, and does nothing else
    updates = new_files()
    for files, tags in updates.items():
        lua = game()
        lua.execute("CHAT = 0 DEFAULT_CHAT_FRAME.AddMessage = function() CHAT = CHAT + 1 end")
        lua.eval("W.Load")("\n".join(f for f in toc_files().split("\n") if f not in files))
        lua.execute("W.Login() EJModel.Run(8) WeeklyRewards_Show() EJModel.Run(3)")
        said = lua.eval("CHAT")
        if not lua.eval("SlashCmdList.BETTERGREATVAULT"):
            check(False, "updated from %s without a restart: %s" % (", ".join(tags), "; ".join(errors(lua))))
            continue
        lua.execute("""BetterGreatVault_OnAddonCompartmentEnter('BetterGreatVault', UIParent)
            BetterGreatVault_OnAddonCompartmentLeave('BetterGreatVault', UIParent)
            SlashCmdList.BETTERGREATVAULT('replay')
            BetterGreatVault_OnBinding('vault')
            BetterGreatVault_OnAddonCompartmentClick('BetterGreatVault', 'LeftButton') EJModel.Run(2)""")
        touched = lua.eval("""(function() for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
            if slot.bgvSlot or slot.bgvFX or slot.bgvHit then return true end end end)()""")
        what = "updated from %s without a restart" % ", ".join(tags)
        check(not errors(lua) and not list(lua.eval("W.BGV.errors").values()), "%s: errors: %s" % (what, "; ".join(errors(lua))))
        check(said == 1 and lua.eval("CHAT") == 4, "%s: said %d times at login, %d in all" % (what, said, lua.eval("CHAT")))
        check(not touched and lua.eval("W.Measure(EJModel.Run, 10)") == 0, "%s: the vault is left alone" % what)
    print("updated without a restart, from each of %d releases: said so, no errors" % sum(map(len, updates.values())))

    # answers the game may hide or leave out one day: a part goes missing, and nothing goes wrong
    for name, how in (("C_WeeklyRewards.GetActivityEncounterInfo", "secret"), ("C_SpecializationInfo.GetSpecializationInfo", "silent")):
        lua = evening(name, how)
        caught = [error["message"] for error in lua.eval("W.BGV.errors").values()]
        check(not errors(lua) and not caught, "%s %s: %s" % (name, how, caught or errors(lua)))

    # the first minutes of a new season
    lua = game()
    lua.eval("W.Load")(toc_files())
    steps = {s["name"]: (s["reads"], s["season"]) for s in lua.eval("W.NewSeason()").values()}
    check(steps["before"][1] == 18, "no season named yet: the last one seen, got %s" % (steps["before"][1],))
    check(steps["named"] == (1, 19), "Season 3 named: the loot lists read again once, got %s" % (steps["named"],))
    check(steps["again"] == (0, 19), "the same season again: nothing read again, got %s" % (steps["again"],))
    check(not errors(lua), "errors in the new season: " + "; ".join(errors(lua)))
    # reward day: what the reveal needs is read before the vault is opened, never at a bad moment
    def reward_day(wait, interrupt="nil"):
        lua = game()
        lua.eval("W.Load")(toc_files())
        seen = lua.eval("W.RewardDay(%s, %s)" % (wait, interrupt))
        check(not errors(lua) and not list(lua.eval("W.BGV.errors").values()), "errors on reward day: " + "; ".join(errors(lua)))
        check(seen["captions"] == seen["hits"] == 9, "a reward chosen, the new week's slots: %d with their text, %d to point at" % (seen["captions"], seen["hits"]))
        return seen
    rushed, ready = reward_day(0.2), reward_day(60)
    print("the reveal opened at once: %d journal reads, %.1f ms, then %d passes; got ready first: %d reads, %.1f ms, %d passes (%d reads before)"
          % (rushed["reveal"], rushed["open"], rushed["passes"], ready["reveal"], ready["open"], ready["passes"], ready["ahead"]))
    check(rushed["reveal"] > 0 and rushed["shown"] == ready["shown"] == 5, "reward day: every reward shown, %s and %s" % (rushed["shown"], ready["shown"]))
    check(ready["ahead"] > 0 and ready["reveal"] == 0 and ready["passes"] == 0, "reward day: ready, the reveal reads nothing")
    check(ready["idle"] == 0, "reward day: got ready, the addon rests: %d" % ready["idle"])
    for name, interrupt in (("combat", "function(on) W.combat = on; if not on then EJModel.Fire('PLAYER_REGEN_ENABLED') end end"),
                            ("an instance", "function(on) W.instance = on; if not on then EJModel.Fire('PLAYER_ENTERING_WORLD', false, false) end end"),
                            ("the Adventure Guide", "function(on) EJModel.AG.Load(); EJModel.Invoke('client', EncounterJournal.SetShown, EncounterJournal, on) end")):
        seen = reward_day(60, interrupt)
        check(seen["held"] == 0, "reward day: nothing read in %s: %d" % (name, seen["held"]))
        check(seen["ahead"] > 0 and seen["reveal"] == 0, "reward day: and all of it after %s: %d, %d" % (name, seen["ahead"], seen["reveal"]))
    lua = game()
    lua.eval("W.Load")(toc_files())
    seen = lua.eval("W.ResetWhileOn()")
    print("the week turned while the player was on: %d looks at loading rewards, %d opened" % (seen["looks"], seen["opened"]))
    check(not errors(lua) and not list(lua.eval("W.BGV.errors").values()), "errors as the week turned: " + "; ".join(errors(lua)))
    check(seen["looks"] > 100 and seen["opened"] == 5, "the week turned: rewards loaded, then opened: %d, %d" % (seen["looks"], seen["opened"]))
    check(seen["texts"] == 0, "the week turned: last week's text on loading rewards, %d times" % seen["texts"])
    check(seen["bare"] == 0, "the week turned: Blizzard's reward button within reach while loading, %d times" % seen["bare"])
    print(fails and "%d whole checks failed" % len(fails) or "whole checks passed")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
