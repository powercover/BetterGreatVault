"""Does the TOC list every version of the game? World of Warcraft's current versions, live and on the
test realms, from Blizzard's own version server, against `## Interface`. One that's missing shows the
addon as out of date to every player on it.

python version_watch.py            prints both; exit 1 when a version is missing
python version_watch.py --issue    (.github/workflows/game-version.yml, every day) opens an issue in the
                                   repository for each missing version, assigned to its owner, whom
                                   GitHub then e-mails. Once for a version on a test realm and once when
                                   it's live; closed again once the TOC lists it.

Only Python's own library, and with --issue GitHub's `gh`, which its runners have.
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.environ.get("BGV_ROOT", os.path.abspath(os.path.join(HERE, "..", "..")))
SERVERS = ("https://us.version.battle.net/v2/products/%s/versions", "http://us.patch.battle.net:1119/%s/versions")
# product -> what it is, and whether players are on it
PRODUCTS = (("wow", "live", True), ("wowt", "the test realm", False), ("wowxptr", "the second test realm", False))
REGIONS = ("us", "eu", "kr", "tw")


def number_of(version):
    """The TOC's number for a version: 12.1.7.71586 -> 120107."""
    major, minor, patch = (int(part) for part in version.split(".")[:3])
    return major * 10000 + minor * 100 + patch


def versions_in(text):
    """The versions a product's page names for REGIONS, oldest first (a patch reaches some regions earlier)."""
    lines = [line for line in text.splitlines() if line and not line.startswith("#")]
    names = [head.split("!")[0] for head in lines[0].split("|")] if lines else []
    if "VersionsName" not in names or "Region" not in names:
        raise ValueError("not a list of versions: %r" % text[:80])
    found = {}
    for line in lines[1:]:
        cells = dict(zip(names, line.split("|")))
        if cells.get("Region") in REGIONS and re.match(r"\d+\.\d+\.\d+", cells.get("VersionsName", "")):
            found[number_of(cells["VersionsName"])] = cells["VersionsName"]
    return [found[number] for number in sorted(found)]


def ask(product, tries=1, pause=20):
    """The product's page, from either server; None when it has no such product."""
    last = None
    for attempt in range(tries):
        if attempt:
            time.sleep(pause)
        for server in SERVERS:
            try:
                request = urllib.request.Request(server % product, headers={"User-Agent": "version-watch"})
                with urllib.request.urlopen(request, timeout=30) as answer:
                    return answer.read().decode("utf-8", "replace")
            except urllib.error.HTTPError as err:
                if err.code in (404, 410):
                    return None
                last = err
            except OSError as err:
                last = err
    raise ConnectionError("Blizzard's version server doesn't answer for %s: %s" % (product, last))


def current(asked=ask):
    """[(what, version, number, live)] of every product, each number once, live ones first."""
    seen, numbers = [], set()
    for product, what, live in PRODUCTS:
        text = asked(product)
        versions = versions_in(text) if text and text.strip() else []
        if live and not versions:
            raise ValueError("Blizzard's version server names no live version")
        for version in versions:
            if number_of(version) not in numbers:
                numbers.add(number_of(version))
                seen.append((what, version, number_of(version), live))
    return seen


def listed(toc=None):
    if toc is None:
        with open(os.path.join(ROOT, "BetterGreatVault.toc"), encoding="utf-8") as handle:
            toc = handle.read()
    return {int(number) for number in re.search(r"^## Interface: *([\d, ]+)", toc, re.M).group(1).split(",")}


def title_of(version, number, live):
    name = ".".join(version.split(".")[:3])
    if live:
        return "Game version %s is live and missing from the TOC (%d)" % (name, number)
    return "Game version %s is on the test realm and not in the TOC yet (%d)" % (name, number)


def body_of(what, version, number, live):
    why = ("Players on it see the addon as out of date." if live
           else "Once it's live, players would see the addon as out of date.")
    return ("Blizzard's version server has %s on %s. %s\n\n"
            "- Check the addon against it: `python tests/kit/compat_check.py --fetch`\n"
            "- Add `%d` to `## Interface` in `BetterGreatVault.toc`, then release.\n\n"
            "Opened by the daily version check (`.github/workflows/game-version.yml`). It closes this once the "
            "TOC lists the version." % (what, version, why, number))


def plan(versions, toc, issues):
    """What to do about them: ([(title, body)] to open, [issue number] to close). `issues` are the
    repository's, open and closed: { number, title, state }. One already opened isn't opened again."""
    titles = {issue["title"] for issue in issues}
    to_open = []
    for what, version, number, live in versions:
        title = title_of(version, number, live)
        if number not in toc and title not in titles:
            to_open.append((title, body_of(what, version, number, live)))
    to_close = []
    for issue in issues:
        ours = re.match(r"Game version [\d.]+ is .* the TOC.* \((\d+)\)$", issue["title"])
        if ours and issue["state"].upper() == "OPEN" and int(ours.group(1)) in toc:
            to_close.append(issue["number"])
    return to_open, to_close


def gh(*args):
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True, encoding="utf-8").stdout


def main():
    issue_mode = "--issue" in sys.argv[1:]
    versions = current(lambda product: ask(product, tries=5 if issue_mode else 1))
    toc = listed()
    print("Blizzard's servers: %s" % ", ".join("%s %s" % (what, version) for what, version, _, _ in versions))
    print("the TOC lists: %s" % ", ".join(str(number) for number in sorted(toc)))
    missing = [title_of(version, number, live) for _, version, number, live in versions if number not in toc]
    for title in missing:
        print("! " + title)
    if not issue_mode:
        return 1 if missing else 0
    issues = json.loads(gh("issue", "list", "--state", "all", "--limit", "500", "--json", "number,title,state"))
    to_open, to_close = plan(versions, toc, issues)
    for title, body in to_open:
        print(gh("issue", "create", "--title", title, "--body", body, "--assignee", os.environ["GITHUB_REPOSITORY_OWNER"]).strip())
    for number in to_close:
        gh("issue", "close", str(number), "--comment", "The TOC lists it now.")
        print("closed issue %d: the TOC lists it now" % number)
    return 0


if __name__ == "__main__":
    sys.exit(main())
