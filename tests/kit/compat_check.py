"""Does the addon fit a game version? Everything it asks the game for (functions, events, widget
methods, enums, constants, atlases, templates, global strings, Blizzard's own functions and frames)
is looked up in the client's own dumps, for the live game and for a test realm.

python compat_check.py [--branches live,ptr2] [--fetch] [--data DIR] [-v]

- The dumps are Ketho's BlizzardInterfaceResources, the interface code Gethe's wow-ui-source (both on
  GitHub), kept in client_data/<branch>/ (not in git: it's Blizzard's code). `--fetch` gets them
  again; the first run gets them anyway.
- A name the live game has and the test realm lacks fails the run: something the addon uses is going
  away. So does a function the addon calls (or an event it listens to) whose arguments, returns,
  data or restrictions changed, until it's listed in ACCEPTED below with why it's fine. What only
  concerns passing the game's "secret" values isn't counted: the addon passes its own numbers.
- Blizzard's Great Vault window, which the addon draws on, is compared line by line.
- A name neither has is an old game's fallback (each is behind a check in the code); `-v` lists them.
- The TOC is checked against Blizzard's version server: a live game or test realm version that
  `## Interface` doesn't list fails too (players would see the addon as out of date).

`python -I` isn't needed: nothing downloaded is run, only read as text.
"""
import io
import os
import re
import shutil
import sys
import urllib.request
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import lua51_lint  # noqa: E402  (the bytecode reader: which globals each file reads)
import version_watch  # noqa: E402  (the game's current versions, against the TOC)

ROOT = os.environ.get("BGV_ROOT", os.path.abspath(os.path.join(HERE, "..", "..")))
DUMPS = "https://raw.githubusercontent.com/Ketho/BlizzardInterfaceResources/%s/Resources/%s.lua"
SOURCE = "https://codeload.github.com/Gethe/wow-ui-source/zip/refs/heads/%s"
DUMP_FILES = ("GlobalAPI", "Events", "WidgetAPI", "ScriptObjectAPI", "Templates", "AtlasInfo", "LuaEnum",
              "Mixins", "Frames", "FrameXML", "GlobalStrings/enUS")
# The addon's own globals and Lua's: not the game's to keep.
OWN = {"BetterGreatVaultDB", "BetterGreatVaultCharDB", "BetterGreatVaultAccountDB"}
LUA = {"_G", "error", "ipairs", "math", "pairs", "pcall", "select", "setmetatable", "string", "table",
       "tonumber", "tostring", "type", "unpack"}
# Changes in a function the addon calls that were looked at and need nothing: name -> the version that
# brought the change, and why it's fine.
ACCEPTED = {
    "FrameAPITooltip:SetText": ("12.2.0", "protected like Show and SetPoint: only on a protected frame in combat,"
                                          " and GameTooltip isn't one"),
    "C_Texture.GetAtlasInfo": ("12.2.0", "one more field in its nine-slice data; the addon reads the file and its"
                                         " four coordinates"),
}
# Blizzard's windows the addon draws on or hooks: any change in their code is worth a look.
HOOKED = ("Blizzard_WeeklyRewards", "Blizzard_WeeklyRewardsUtil")

args = sys.argv[1:]


def option(name, default=None):
    return args[args.index(name) + 1] if name in args else default


VERBOSE = "-v" in args
BRANCHES = option("--branches", "live,ptr2").split(",")
DATA = os.path.abspath(option("--data", os.path.join(HERE, "client_data")))


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "compat-check"}), timeout=120) as r:
        return r.read()


def fetch(branch):
    """The branch's dumps and interface code into DATA/<branch>, unless they're there."""
    folder = os.path.join(DATA, branch)
    if os.path.isdir(folder) and "--fetch" not in args:
        return folder
    print("getting %s's client data..." % branch)
    # into a folder of its own first: a download that breaks off leaves what was there
    fresh = os.path.normpath(folder + ".new")
    shutil.rmtree(fresh, ignore_errors=True)
    for name in DUMP_FILES:
        path = os.path.join(fresh, "Resources", name + ".lua")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as out:
            out.write(get(DUMPS % (branch, name)))
    with zipfile.ZipFile(io.BytesIO(get(SOURCE % branch))) as archive:
        for info in archive.infolist():
            inner = info.filename.split("/", 1)[-1]
            wanted = inner == "version.txt" or (inner.startswith("Interface/AddOns/Blizzard_")
                                                and inner.endswith((".lua", ".xml", ".toc")))
            target = os.path.normpath(os.path.join(fresh, "source", inner))
            if not wanted or not target.startswith(fresh + os.sep):
                continue
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as out:
                out.write(archive.read(info))
    shutil.rmtree(folder, ignore_errors=True)
    os.rename(fresh, folder)
    return folder


# --- what the client has -----------------------------------------------------------------------------


class Client:
    def __init__(self, branch, folder):
        self.branch, self.folder = branch, folder
        self.resources = os.path.join(folder, "Resources")
        self.source = os.path.join(folder, "source")
        version = os.path.join(self.source, "version.txt")
        self.version = read(version).strip() if os.path.exists(version) else "?"
        listed = re.compile(r'^\s*"([^"]+)",', re.M)
        dump = lambda name: read(os.path.join(self.resources, *name.split("/")) + ".lua")
        self.api = set(listed.findall(dump("GlobalAPI")))
        self.framexml = set(listed.findall(dump("FrameXML")))
        self.mixins = set(listed.findall(dump("Mixins")))
        self.frames = set(listed.findall(dump("Frames")))
        self.events = set(listed.findall(dump("Events")))
        self.methods = set(re.findall(r'"(\w+)"', dump("WidgetAPI"))) | set(re.findall(r'"(\w+)"', dump("ScriptObjectAPI")))
        self.templates = set(re.findall(r'^\s*\["?([^"\]]+)"?\] = \{type', dump("Templates"), re.M))
        self.templates |= set(re.findall(r'^\s*(\w+) = \{type', dump("Templates"), re.M))
        self.atlases = {a.lower() for a in re.findall(r'^\t\t\["([^"]+)"\]', dump("AtlasInfo"), re.M)}
        self.strings = set(re.findall(r'^_G\["([^"]+)"\]', dump("GlobalStrings/enUS"), re.M))
        self.strings |= set(re.findall(r'^([A-Z][A-Z0-9_]*) = ', dump("GlobalStrings/enUS"), re.M))
        self.enums = {}
        current = None
        for line in dump("LuaEnum").splitlines():
            head = re.match(r"^\t(\w+) = \{", line)
            field = re.match(r"^\t\t(\w+) = ([^,]+),", line)
            if head:
                current = self.enums.setdefault(head.group(1), {})
            elif field and current is not None:
                current[field.group(1)] = field.group(2)
        self.docs, self.types = {}, {}
        self.read_docs()
        self.last_names = {a.rsplit(".", 1)[-1] for a in self.api | self.framexml}
        self.words = None

    def read_docs(self):
        """Blizzard's API documentation: each function's, event's and data type's block of text."""
        folder = os.path.join(self.source, "Interface", "AddOns", "Blizzard_APIDocumentationGenerated")
        if not os.path.isdir(folder):
            return
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".lua"):
                continue
            text = read(os.path.join(folder, name))
            space = re.search(r'^\tNamespace = "([^"]+)"', text, re.M)
            script_object = re.search(r'^\tType = "ScriptObject"', text, re.M)
            for section in ("Functions", "Events", "Tables"):
                body = re.search(r"^\t%s =\n\t\{\n(.*?)^\t\}," % section, text, re.M | re.S)
                for block in re.findall(r"^\t\t\{\n(.*?)^\t\t\},", body.group(1) if body else "", re.M | re.S):
                    title = re.search(r'^\t\t\tName = "([^"]+)"', block, re.M).group(1)
                    if section == "Tables":
                        self.types[title] = block
                    elif section == "Events":
                        literal = re.search(r'LiteralName = "([^"]+)"', block)
                        self.docs["event " + (literal.group(1) if literal else title)] = block
                    elif script_object:
                        self.docs[name.replace("Documentation.lua", "") + ":" + title] = block
                    else:
                        self.docs[(space.group(1) + "." if space else "") + title] = block

    def documented(self, key, shared):
        """A function's or event's block with the data types it takes and gives, tidied to compare
        (the types `shared` by both versions: one that's only documented in one says nothing)."""
        if key not in self.docs:
            return None
        parts, seen, queue = [], set(), [self.docs[key]]
        while queue:
            block = queue.pop(0)
            # passing secret values is the game's business: the addon passes its own numbers
            parts.append(re.sub(r"\s+", " ", re.sub(r"^\s*SecretArguments\w* = .*$", "", block, flags=re.M)))
            for kind in re.findall(r'(?:Type|InnerType) = "(\w+)"', block):
                if kind in shared and kind not in seen:
                    seen.add(kind)
                    queue.append(self.types[kind])
        return " | ".join(parts)

    def in_source(self, word):
        """Whether Blizzard's interface code has the word at all (a field or function of its frames)."""
        if self.words is None:
            self.words = set()
            for folder, _, names in os.walk(os.path.join(self.source, "Interface", "AddOns")):
                if "APIDocumentation" in folder:
                    continue
                for name in names:
                    self.words.update(re.findall(r"\w+", read(os.path.join(folder, name))))
        return word in self.words

    def has_global(self, name):
        return (name in self.api or name in self.framexml or name in self.mixins or name in self.frames
                or name in self.strings or any(a.startswith(name + ".") for a in self.spaces()))

    def spaces(self):
        return self.api | self.framexml


# --- what the addon asks for ---------------------------------------------------------------------------


def strip(text):
    """The Lua source without comments; strings stay."""
    out, i, n = [], 0, len(text)
    while i < n:
        ch = text[i]
        if ch in "\"'":
            j = i + 1
            while j < n and text[j] != ch:
                j += 2 if text[j] == "\\" else 1
            out.append(text[i:j + 1])
            i = j + 1
        elif text.startswith("--[[", i):
            i = text.find("]]", i) + 2
        elif text.startswith("--", i):
            end = text.find("\n", i)
            i = n if end < 0 else end
        else:
            out.append(ch)
            i += 1
    return "".join(out)


class Addon:
    def __init__(self):
        self.globals, self.fields, self.methods, self.words, self.own, self.fields_set = {}, {}, {}, {}, set(), set()
        lua = lua51_lint.LuaRuntime(encoding=None, unpack_returned_tuples=True)
        dump = lua.eval(b"function(p) return string.dump(assert(loadfile(p))) end")
        for path in lua51_lint.files():
            name = os.path.relpath(path, ROOT).replace("\\", "/")
            if name.startswith("Locales/"):
                continue
            reader = lua51_lint.Reader(dump(path.encode("utf-8")))
            reader.header()
            out = {"globals": [], "functions": []}
            reader.function(out)
            for is_write, global_name, line in out["globals"]:
                if not is_write:
                    self.globals.setdefault(global_name, "%s:%d" % (name, line))
            text = strip(read(path))
            for number, line in enumerate(text.split("\n"), 1):
                where = "%s:%d" % (name, number)
                for match in re.finditer(r"(?<![\w.:])([A-Z]\w*)\.(\w+)(?:\.(\w+))?", re.sub(r'"[^"]*"', '""', line)):
                    self.fields.setdefault(match.groups(), where)
                for method in re.findall(r"[\w\])]:(\w+)\s*\(", re.sub(r'"[^"]*"', '""', line)):
                    self.methods.setdefault(method, where)
                for method in re.findall(r"[\w\])]\.(\w+)\b", re.sub(r'"[^"]*"', '""', line)):
                    self.words.setdefault(method, where)
                for quoted in re.findall(r'"([^"]*)"', line):
                    self.words.setdefault('"' + quoted, where)
                self.own.update(re.findall(r"function [\w.]*[.:](\w+)", line))
                self.own.update(re.findall(r"\.(\w+)\s*=\s*function", line))
                bare = re.sub(r'"[^"]*"', '""', line)
                self.fields_set.update(re.findall(r"(\w+)\s*=(?!=)", bare))
                for several in re.findall(r"((?:[\w.\[\]]+\s*,\s*)+[\w.\[\]]+)\s*=(?!=)", bare):
                    self.fields_set.update(re.findall(r"(\w+)", several))
        self.own.update({"find", "format", "gsub", "gmatch", "match", "lower", "upper", "sub", "byte", "rep", "len"})

    def quoted(self):
        return {word[1:]: where for word, where in self.words.items() if word.startswith('"')}


# --- the checks ------------------------------------------------------------------------------------------


def report(title, rows):
    print("%-26s %s" % (title, "ok" if not rows else "%d to look at" % len(rows)))
    for row in rows:
        print("      ! " + row)
    return len(rows)


def check_versions():
    listed = version_watch.listed()
    try:
        versions = version_watch.current()
    except (OSError, ValueError) as err:
        print("      (%s)" % err)
        return 0
    print("Blizzard's servers: %s; the TOC lists %s" % (
        ", ".join("%s %s" % (what, version) for what, version, _, _ in versions), ", ".join(str(n) for n in sorted(listed))))
    return report("TOC against the servers", ["%s is on %s: add %d to ## Interface" % (what, version, number)
                                              for what, version, number, _ in versions if number not in listed])


def main():
    problems = check_versions()
    clients = [Client(branch, fetch(branch)) for branch in BRANCHES]
    first, last = clients[0], clients[-1]
    print("dumps: " + ", ".join("%s %s" % (c.branch, c.version) for c in clients))
    addon = Addon()
    old = []

    def compare(names, has, what):
        """Names the first client has and the last lacks; what neither has is an old fallback."""
        gone = []
        for name in sorted(names):
            if has(first, name) and not has(last, name):
                gone.append("%s %s (%s)" % (what, name, names[name]))
            elif not has(first, name) and not has(last, name):
                old.append("%s %s (%s)" % (what, name, names[name]))
        return gone

    used = {n: w for n, w in addon.globals.items() if n not in OWN and n not in LUA and n != "Enum"}
    known = lambda c, n: c.has_global(n) or c.in_source(n)
    problems += report("globals: %d" % len(used), compare(used, known, "global"))

    calls, enums = {}, {}
    for (space, field, value), where in addon.fields.items():
        if space == "Enum":
            enums.setdefault(field + ("." + value if value else ""), where)
        elif space in used:
            calls.setdefault(space + "." + field, where)

    def has_call(client, name):
        space, field = name.split(".", 1)
        return name in client.spaces() or (not space.startswith("C_") and client.in_source(field))

    problems += report("functions in tables: %d" % len(calls), compare(calls, has_call, "function"))

    def has_enum(client, name):
        table, _, value = name.partition(".")
        return table in client.enums and (not value or value in client.enums[table])

    rows = compare(enums, has_enum, "enum")
    for name, where in sorted(enums.items()):
        table, _, value = name.partition(".")
        if value and has_enum(first, name) and has_enum(last, name) and first.enums[table][value] != last.enums[table][value]:
            rows.append("enum %s was %s, now %s (%s)" % (name, first.enums[table][value], last.enums[table][value], where))
    problems += report("enums: %d" % len(enums), rows)

    methods = {m: w for m, w in addon.methods.items() if m not in addon.own}
    problems += report("widget methods: %d" % len(methods),
                       compare(methods, lambda c, m: m in c.methods or c.in_source(m), "method"))

    quoted = addon.quoted()
    events = {q: w for q, w in quoted.items() if any(q in c.events for c in clients)}
    problems += report("events: %d" % len(events), compare(events, lambda c, e: e in c.events, "event"))
    strings = {q: w for q, w in quoted.items() if q not in events and re.fullmatch(r"[A-Z][A-Z0-9_]{3,}", q)
               and any(q in c.strings for c in clients)}
    problems += report("global strings: %d" % len(strings), compare(strings, lambda c, s: s in c.strings, "string"))
    atlases = {q: w for q, w in quoted.items() if any(q.lower() in c.atlases for c in clients)}
    problems += report("atlases: %d" % len(atlases), compare(atlases, lambda c, a: a.lower() in c.atlases, "atlas"))
    templates = {q: w for q, w in quoted.items() if any(q in c.templates for c in clients)}
    problems += report("templates and fonts: %d" % len(templates),
                       compare(templates, lambda c, t: t in c.templates, "template"))

    # fields and functions of Blizzard's frames (WeeklyRewardsFrame.Activities...): words its code has
    fields = {w: where for w, where in addon.words.items() if not w.startswith('"') and not w.isdigit()
              and w not in addon.own and w not in addon.fields_set}
    problems += report("fields of its frames: %d" % len(fields), compare(
        fields, lambda c, f: c.in_source(f) or f in c.methods or f in c.last_names, "field"))

    # Blizzard's documentation of every function called and event listened to
    changed, looked = [], 0
    shared = set(first.types) & set(last.types)
    keys = {name: where for name, where in {**used, **calls}.items()}
    keys.update({"event " + event: where for event, where in events.items()})
    by_method = {}
    for key in first.docs:
        if ":" in key:
            by_method.setdefault(key.split(":")[1], []).append(key)
    for method, where in addon.methods.items():
        keys.update({key: where for key in by_method.get(method, ())})
    for key, where in sorted(keys.items()):
        before, after = first.documented(key, shared), last.documented(key, shared)
        looked += before is not None
        if before is not None and before != after and key not in ACCEPTED:
            changed.append("%s documented differently (%s)" % (key, where))
    problems += report("their documentation: %d" % looked, changed)

    # Blizzard's own windows the addon draws on, apart from white space and the XML header
    rows = []
    for name in HOOKED:
        texts = []
        for client in (first, last):
            found, folder = {}, os.path.join(client.source, "Interface", "AddOns", name)
            for inner, _, files in os.walk(folder):
                for file in files:
                    path = os.path.join(inner, file)
                    found[os.path.relpath(path, folder)] = re.sub(r"\s+", " ", re.sub(r"<Ui [^>]*>", "", read(path), count=1)).strip()
            texts.append(found)
        for file in sorted(set(texts[0]) | set(texts[1])):
            if texts[0].get(file) != texts[1].get(file):
                rows.append("%s\\%s changed" % (name, file))
    problems += report("windows it draws on: %d" % len(HOOKED), rows)

    print("old games' fallbacks and the addon's own fields: %d%s" % (len(old), "" if VERBOSE else " (-v lists them)"))
    if VERBOSE:
        for row in old:
            print("      " + row)
    print("compatibility: %s" % ("no problems" if not problems else "%d to look at" % problems))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
