"""version_watch.py without the internet: pages as Blizzard's server writes them, the repository's issues
as `gh` lists them. A missing version becomes one issue on a test realm and one more once it's live, never
the same twice, and they close once the TOC lists it."""
import sys

import version_watch as watch

fails = 0


def check(ok, message):
    global fails
    if not ok:
        fails += 1
        print("WATCH FAIL:", message)


def page(**regions):
    rows = ["Region!STRING:0|BuildConfig!HEX:16|BuildId!DEC:4|VersionsName!String:0|ProductConfig!HEX:16", "## seqn = 4204305"]
    rows += ["%s|33705b012b953d21|%s|%s|53020d32" % (region, version.split(".")[-1], version) for region, version in regions.items()]
    return "\n".join(rows) + "\n"


# --- reading the pages ----------------------------------------------------------------------------------
check(watch.number_of("12.1.7.71586") == 120107 and watch.number_of("13.0.12.80000") == 130012, "a version's TOC number")
check(watch.versions_in(page(us="12.2.0.71600", eu="12.1.7.71586", cn="12.0.5.1")) == ["12.1.7.71586", "12.2.0.71600"],
      "patch day: America's version and Europe's, China's left out")
try:
    watch.versions_in("<html>maintenance</html>")
    check(False, "a page that isn't a list of versions is refused")
except ValueError:
    pass

pages = {"wow": page(us="12.1.7.71586", eu="12.1.7.71586"), "wowt": page(us="12.1.7.71238"), "wowxptr": page(us="12.2.0.71569")}
versions = watch.current(pages.get)
check([(v[2], v[3]) for v in versions] == [(120107, True), (120200, False)], "each version once, live first: %s" % versions)
check([v[2] for v in watch.current({"wow": pages["wow"]}.get)] == [120107], "no test realm running: the live game alone")
try:
    watch.current({"wowt": pages["wowt"]}.get)
    check(False, "no live version: that's a failure, not silence")
except ValueError:
    pass
check(watch.listed("## Title: x\n## Interface: 120100, 120107\n") == {120100, 120107}, "the TOC's list")
check(120107 in watch.listed(), "the addon's own TOC is read")

# --- what to do ------------------------------------------------------------------------------------------
issues, toc = [], {120100, 120107}


def run(versions):
    """What the daily run would do to `issues`; how many it opened and closed."""
    to_open, to_close = watch.plan(versions, toc, issues)
    for title, body in to_open:
        issues.append({"number": len(issues) + 1, "title": title, "state": "OPEN"})
        check("## Interface" in body and "@" not in body, "an issue says what to do, and mentions nobody: " + body)
    for number in to_close:
        issues[number - 1]["state"] = "CLOSED"
    return len(to_open), len(to_close)


check(run(watch.current({"wow": pages["wow"]}.get)) == (0, 0), "all listed: nothing to say")
check(run(versions) == (1, 0) and "test realm" in issues[0]["title"] and "120200" in issues[0]["title"], "a test realm's new version: one issue")
check(run(versions) == (0, 0), "the next day: not again")
issues[0]["state"] = "CLOSED"
check(run(versions) == (0, 0), "closed by its reader: not opened again")
issues[0]["state"] = "OPEN"
live = watch.current({"wow": page(us="12.2.0.72000", eu="12.1.7.71586")}.get)
check(run(live) == (1, 0) and "is live" in issues[1]["title"], "live and still missing: said once more")
check(run(live) == (0, 0), "and not every day")
issues.append({"number": 3, "title": "Game version 12.2.0 breaks the loot table", "state": "OPEN"})
toc.add(120200)
check(run(live) == (0, 2) and issues[2]["state"] == "OPEN", "listed: its issues close, a player's own stays: %s" % issues)
check(run(live) == (0, 0), "and that's all")

print("version watch checks passed" if fails == 0 else "%d version watch checks failed" % fails)
sys.exit(1 if fails else 0)
