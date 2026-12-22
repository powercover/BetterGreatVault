"""The loot table's "Characters" page (CharacterPage.lua) in the whole game's model (whole.lua) with real
geometry (render/geometry.lua): who is listed and in what order, what each row and its tooltip say, removing
one, the tabs between the window's views, the popup's line, and that nothing overlaps at any window width and
text size.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import whole_test  # noqa: E402

HELPERS = """
function Walk(frame, visit)
    for _, child in ipairs(frame.__children or {}) do
        visit(child)
        Walk(child, visit)
    end
end
function Rows()
    local rows = {}
    if BetterGreatVaultLootTable then
        Walk(BetterGreatVaultLootTable, function(frame)
            if frame.character and frame:IsVisible() then rows[#rows + 1] = frame end
        end)
    end
    table.sort(rows, function(a, b) return a:GetTop() > b:GetTop() end)
    return rows
end
function Row(name)
    for _, row in ipairs(Rows()) do
        if row.character.name == name then return row end
    end
end
function Plain(text)
    return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
function Chips(row)
    local out = {}
    for _, group in ipairs(row.chips) do
        local texts = {}
        for _, chip in ipairs(group) do texts[#texts + 1] = chip.fill:IsShown() and chip.text:GetText() or "none" end
        out[#out + 1] = table.concat(texts, " ")
    end
    return table.concat(out, " | ")
end
-- every text the window shows, whatever it's in
function Texts()
    local out = {}
    local function Look(frame)
        for _, region in ipairs(frame.__regions or {}) do
            if region.GetText and region:IsVisible() and (region:GetText() or "") ~= "" then out[#out + 1] = Plain(region:GetText()) end
        end
    end
    Look(BetterGreatVaultLootTable)
    Walk(BetterGreatVaultLootTable, Look)
    return table.concat(out, "\\n")
end
-- clicks an option on the settings page
function Option(label)
    Walk(W.settingsPage, function(frame)
        if frame.label and frame.label.GetText and frame.label:GetText() == label then W.Click(frame) end
    end)
end
function Tab(mode)
    local found
    Walk(BetterGreatVaultLootTable, function(frame)
        if frame.mode == mode and frame.label then found = frame end
    end)
    return found
end
function Gold(mode)
    local r, g = Tab(mode).label:GetTextColor()
    return math.abs(r - 0.85) < 0.01 and math.abs(g - 0.65) < 0.01
end
function Tip()
    return Plain(table.concat(GameTooltip.__texts or {}, "\\n"))
end
function Menu(label, pick)
    local menu = W.menus[#W.menus]
    for _, entry in ipairs(menu.entries) do
        if Plain(entry.text) == label then
            if pick then EJModel.Invoke("addon", entry.choose) end
            return true
        end
    end
    return false
end
"""


class Game:
    def __init__(self, setup="", alts=True):
        self.lua = lua = whole_test.game()
        lua.globals().TextWidth = lambda text, size: len(text) * size * 0.56
        lua.execute(whole_test.read(os.path.join(whole_test.HERE, "render", "geometry.lua")))
        lua.execute(setup)
        lua.eval("W.Load")(whole_test.toc_files())
        lua.execute(HELPERS)
        lua.execute("W.Login() EJModel.Run(8) W.PlaceVault()")
        if alts:
            lua.execute("W.Alts()")

    def do(self, code):
        self.lua.execute(code)
        return self

    def get(self, code):
        return self.lua.eval(code)

    def run(self, seconds):
        self.lua.eval("EJModel.Run")(seconds)
        return self

    def names(self):
        return [row["character"]["name"] for row in self.get("Rows()").values()]

    def faults(self):
        found = ["%dx %s" % (count, text) for text, (count, _) in whole_test.errors(self.lua).items()]
        return found + ["caught %dx %s" % (e["count"], e["message"]) for e in self.get("W.BGV.errors").values()]


def main():
    fails, passed = [], [0]

    def check(ok, message):
        if ok:
            passed[0] += 1
        else:
            fails.append(message)
            print("PAGE FAIL: " + message)

    def clean(game, where):
        for fault in game.faults():
            check(False, "%s: %s" % (where, fault))
        check(True, where)

    # --- who is listed, in what order, and what each row says
    game = Game()
    game.do("W.Slash('alts')").run(1)
    names = game.names()
    check(names == ["Ilyssane", "Brannoch", "Veshkar", "Tester", "Mirelwen", "Oldhand", "Tok"], "rewards waiting first, then the most unlocked: %s" % names)
    texts = game.get("Texts()")
    for wanted in ("2 with rewards waiting", "CHARACTER", "RAIDS", "DUNGEONS", "WORLD", "REWARDS", "LAST SEEN", "Below the maximum level, not listed: 1"):
        check(wanted in texts, "the page says: " + wanted)
    for other in ("ITEM LEVEL", "SECONDARY STATS", "Contents", "Loot Spec: Balance (current)"):
        check(other not in texts, "and nothing of the loot table's: " + other)
    chips = {name: game.get("Chips(Row('%s'))" % name) for name in names}
    check(chips["Veshkar"] == "344 334 334 | 318 318 318 | 305 305 305", "a full vault's item levels: " + chips["Veshkar"])
    check(chips["Mirelwen"] == "318 3/4 3/6 | 318 315 5/8 | 1/2 1/4 1/8", "and how far the others are: " + chips["Mirelwen"])
    check(chips["Brannoch"] == "0/2 0/4 0/6 | 0/1 0/4 0/8 | 0/2 0/4 0/8", "a week that ended since starts from nothing: " + chips["Brannoch"])
    check(chips["Oldhand"] == chips["Brannoch"], "so does one from another season")
    said = {name: "%s / %s / %s" % tuple(game.get("Plain(Row('%s').%s:GetText())" % (name, part)) for part in ("status", "levels", "seen")) for name in names}
    check(said["Ilyssane"] == "Rewards waiting / 315 x2, 312, 305 x2 / 3h ago", "rewards left unchosen: " + said["Ilyssane"])
    check(said["Brannoch"] == "Rewards waiting / 344, 334 x2, 318 x3, 305 x3 / 5d ago", "the ended week's rewards: " + said["Brannoch"])
    check(said["Veshkar"] == "9 of 9 unlocked /  / 40m ago", said["Veshkar"])
    check(said["Tester"].endswith("/ Now"), "the character being played: " + said["Tester"])
    check(said["Oldhand"].startswith("0 of 9 unlocked"), "a season ago: its rewards are gone: " + said["Oldhand"])
    check(game.get("Row('Brannoch').wash:IsShown() and Row('Brannoch').edge:IsShown() and not Row('Veshkar').wash:IsShown()"), "those with rewards waiting stand out")
    check(game.get("#W.Running()") == 0, "nothing runs once the rows are in")
    check(not game.get("BetterGreatVaultLootTable:GetScript('OnUpdate')"), "nor the window")

    # --- the tooltip
    game.do("W.Point(Row('Ilyssane'))")
    tip = game.get("Tip()")
    for wanted in ("Ilyssane = The Forgotten Coast", "Rewards waiting", "Raids = 305 (Normal), 305 (Normal)", "Dungeons = 315 (+9), 315 (+9), 312 (+9)",
                   "This week", "Raids = 318 (Heroic), 3/4, 3/6", "World = 1/2, 1/4, 1/8", "Last seen = 3h ago", "Right-click to remove it from the list."):
        check(wanted in tip.split("\n"), "the tooltip says: %s in %r" % (wanted, tip))
    check("World = " not in tip.split("This week")[0], "a row with nothing earned isn't mentioned")
    game.do("W.Point(Row('Tester'))")
    check("The character you're playing." in game.get("Tip()") and "Right-click" not in game.get("Tip()"), "yours has no removing to offer")
    game.do("W.Point(nil)")
    check(not game.get("GameTooltip:IsShown()"), "and goes with the pointer")

    # --- removing one; this character is kept or not by its setting
    game.do("W.Click(Row('Mirelwen'), 'LeftButton')")
    check(game.get("#W.menus") == 0, "a left click does nothing")
    game.do("W.Click(Row('Mirelwen'), 'RightButton')")
    check(game.get("Menu('Mirelwen')") and game.get("Menu('Remove from the list', true)"), "a right click offers to remove it")
    game.run(0.5)
    check("Mirelwen" not in game.names() and len(game.names()) == 6, "it's gone at once")
    check(game.get("BetterGreatVaultAccountDB.characters['Player-1-0D'] == nil"), "from the saved file too")
    game.do("W.Click(Row('Tester'), 'RightButton')")
    check(not game.get("Menu('Remove from the list')") and game.get("Menu('Track this character', true)"), "yours can stop being tracked")
    game.run(0.5)
    check("Tester" not in game.names() and "This character isn't tracked (settings)." in game.get("Texts()"), "then it isn't listed, and the page says why")
    game.do("EJModel.Fire('WEEKLY_REWARDS_UPDATE')").run(3)
    check("Tester" not in game.names(), "nor after the vault's next update")
    game.do("W.BGV.Characters.SetTracked(true)").run(0.5)
    check("Tester" in game.names(), "until it's tracked again")
    clean(game, "the page")

    # --- the page follows what happens while it's open
    game = Game()
    game.do("W.BGV.LootTable.ShowCharacters()").run(1)
    before = game.get("Chips(Row('Tester'))")
    game.do("W.Progress(3, 1)").run(3)
    after = game.get("Chips(Row('Tester'))")
    check(before != after and "5/6" in before and "5/6" not in after, "a slot unlocked meanwhile: %s, then %s" % (before, after))
    game.do("BetterGreatVaultDB.onlyMaxLevel = false W.BGV.LootTable.RefreshCharacters()").run(0.5)
    check("Youngling" in game.names() and "Below the maximum level" not in game.get("Texts()"), "every character, if wanted")
    check(game.get("Plain(Row('Youngling').name:GetText())") == "Youngling  45", "with the level of one that isn't at the top")
    check(game.get("Chips(Row('Youngling'))") == "none none none | none none none | none none none", "and no chips for a vault it doesn't have")
    game.do("EJModel.server.start = EJModel.server.start + C_DateAndTime.GetSecondsUntilWeeklyReset() + 60 W.TurnWeek() EJModel.Fire('WEEKLY_REWARDS_UPDATE')").run(4)
    check(game.get("Row('Tester').character.waiting"), "the week turns: this character's rewards wait")
    check(all(game.get("Row('%s').character.waiting" % name) for name in ("Veshkar", "Mirelwen", "Brannoch")), "and those of the others that had unlocked something")
    check(not game.get("Row('Tok').character.waiting"), "but not of one that hadn't")
    clean(game, "while it's open")

    # --- the window's views: the tabs, and the ways in
    game = Game()
    game.do("BetterGreatVault_OnBinding('loot')").run(3)
    check(game.get("Gold('vault') and not Gold('database') and not Gold('characters')"), "the view shown is in gold")
    game.do("""Walk(BetterGreatVaultLootTable, function(frame)
        if frame.kind == 'slot' and frame.label:GetText() == 'Slot 2' and not chosen then chosen = true W.Click(frame) end
    end)""").run(2)
    chosen = game.get("Texts()").split("\n")
    title = next(line for line in chosen if line.startswith("Slot 2"))
    game.do("W.Click(Tab('characters'))").run(1)
    check(game.get("Gold('characters')") and len(game.names()) == 7, "a click on a name leads there")
    game.do("W.Click(Tab('characters'))").run(0.1)
    check(len(game.names()) == 7, "a click on the one shown does nothing")
    game.do("W.Point(Tab('vault'))")
    check(game.get("Tab('vault').underline:IsShown()"), "the others light up under the pointer")
    game.do("W.Click(Tab('vault')) W.Point(nil)").run(2)
    texts = game.get("Texts()")
    check(title in texts and "Contents" in texts and "SECONDARY STATS" in texts and "LAST SEEN" not in texts, "back in the loot table, at the slot it was at")
    check(not game.get("Tab('vault').underline:IsShown()"), "without the line under its name")
    cleared = game.get("""(function()
        local count, clear = 0, W.BGV.Rewards.ClearDatabase
        W.BGV.Rewards.ClearDatabase = function(...) count = count + 1 return clear(...) end
        return function() return count end
    end)()""")
    game.do("W.Click(Tab('database'))").run(3)
    check("Loot sources" in game.get("Texts()") and cleared() == 0, "the database")
    game.do("W.Click(Tab('characters'))").run(1)
    check(cleared() == 1 and len(game.names()) == 7 and "Loot sources" not in game.get("Texts()"), "which frees its reads when left for another view")
    game.do("BetterGreatVaultLootTable:Hide() W.BGV.LootTable.Show(W.BGV.GreatVault.GetSnapshot()[1])").run(2)
    texts = game.get("Texts()")
    check("Contents" not in texts and game.get("Gold('vault')"), "one slot's loot has the whole width")
    game.do("W.Click(Tab('vault'))").run(1)
    check("Contents" in game.get("Texts()"), "and its name leads to the loot of all")
    game.do("W.Slash('alts')").run(1)
    check(len(game.names()) == 7, "/bgv alts, with the window open on something else")
    game.do("W.Slash('alts')").run(0.5)
    check(not game.get("BetterGreatVaultLootTable:IsShown()"), "and again to close it")
    game.do("W.Slash('db')").run(1).do("W.Slash('db')").run(0.5)
    check(not game.get("BetterGreatVaultLootTable:IsShown()"), "the database's own way in is as it was")
    game.do("BetterGreatVault_OnBinding('loot')").run(1)
    check(game.get("Gold('vault')") and "Contents" in game.get("Texts()"), "and the loot table's")
    clean(game, "the views")

    # --- the popup's line, and /bgv status
    game = Game()
    game.do("W.Point(BetterGreatVaultMinimapButton)").run(0.5)
    check(game.get("BetterGreatVaultMinimapPopup.altsText:GetText()") == "2 with rewards waiting" and game.get("BetterGreatVaultMinimapPopup.altsText:IsVisible()"), "the popup: how many alts have rewards")
    tall = game.get("BetterGreatVaultMinimapPopup:GetHeight()")
    game.do("W.Point(nil) BetterGreatVaultDB.popupAlts = false W.Point(BetterGreatVaultMinimapButton)").run(0.5)
    check(not game.get("BetterGreatVaultMinimapPopup.altsText:IsVisible()") and game.get("BetterGreatVaultMinimapPopup:GetHeight()") == tall - 23, "not if it isn't wanted")
    game.do("W.Point(nil) BetterGreatVaultDB.popupAlts = true")
    status = [line for line in game.get("W.BGV.Minimap.StatusLines()").values()]
    check("Alts: 2 with rewards waiting" in status, "/bgv status says it too: %s" % status)
    clean(game, "the popup")
    game = Game(alts=False)
    game.do("W.Point(BetterGreatVaultMinimapButton)").run(0.5)
    check(not game.get("BetterGreatVaultMinimapPopup.altsText:IsVisible()"), "and nothing of alts there aren't")
    game.do("W.Point(nil) W.BGV.LootTable.ShowCharacters()").run(1)
    check(game.names() == ["Tester"], "a player's first character is listed by itself")
    texts = game.get("Texts()")
    check("Your other characters are listed here once you've logged in to them." in texts and "No rewards waiting" in texts, "and told how the others get there")
    clean(game, "one character")

    # --- many characters: only the rows in view exist, and the wheel goes through them
    game = Game()
    game.do("""for number = 1, 60 do
        local copy = {}
        for key, value in pairs(BetterGreatVaultAccountDB.characters["Player-1-0C"]) do copy[key] = value end
        copy.name = string.format("Number%02d", number)
        BetterGreatVaultAccountDB.characters["Player-9-" .. number] = copy
    end W.BGV.LootTable.ShowCharacters()""").run(1)
    count = len(game.names())
    check(8 <= count <= 16, "a long list paints what's in view: %d rows" % count)
    first = game.names()[0]
    game.do("""Walk(BetterGreatVaultLootTable, function(frame)
        if frame.__scripts.OnMouseWheel then for _ = 1, 12 do EJModel.RunScript(frame, 'OnMouseWheel', -1) end end
    end)""").run(2)
    check(first not in game.names() and len(game.names()) <= 18, "scrolling brings others in: %s" % game.names()[:3])
    check(game.get("#W.Running()") == 0, "and stops")
    made = game.get("W.regions")
    game.do("BetterGreatVaultLootTable:Hide() W.BGV.LootTable.ShowCharacters()").run(1)
    check(game.get("W.regions") == made, "opening it again makes nothing new")
    clean(game, "a long list")

    # --- nothing overlaps or leaves the row, at any width and text size
    game = Game("BetterGreatVaultCharDB = { onlyMaxLevel = false }")
    game.do("""function Spots(row)
        local spots = {}
        local function Add(name, region)
            if region:IsShown() then
                local l, r, b, t = W.Rect(region)
                spots[#spots + 1] = { name = name, l = l, r = r, b = b, t = t }
            end
        end
        Add("name", row.name)
        for g, group in ipairs(row.chips) do for i, chip in ipairs(group) do Add("chip " .. g .. "." .. i, chip.fill) end end
        Add("status", row.status)
        Add("seen", row.seen)
        return spots
    end""")
    for width in (840, 900, 1000, 1400):
        for offset in (-5, 0, 2, 5):
            game.do("BetterGreatVaultDB.fontSize = %d W.BGV.Utils.ApplyFontSize() W.BGV.LootTable.ShowCharacters() BetterGreatVaultLootTable:SetWidth(%d) W.BGV.LootTable.RefreshCharacters()" % (offset, width)).run(0.5)
            for who in ("Brannoch", "Veshkar"):
                left, right, bottom, top = game.get("{W.Rect(Row('%s'))}" % who).values()
                end = left
                for spot in game.get("Spots(Row('%s'))" % who).values():
                    check(spot["l"] >= end - 0.01 and spot["r"] > spot["l"], "%d wide, text %+d: %s of %s starts after what's before it" % (width, offset, spot["name"], who))
                    end = spot["r"]
                check(end <= right + 0.01, "%d wide, text %+d: %s keeps to its row" % (width, offset, who))
                chip = game.get("Row('%s').chips[1][1].fill:GetHeight()" % who)
                check(chip + 8 <= top - bottom, "and its chips to its height")
            tabs = [game.get("{W.Rect(Tab('%s'))}" % mode) for mode in ("vault", "database", "characters")]
            check(all(tabs[i][2] <= tabs[i + 1][1] for i in (0, 1)), "%d wide, text %+d: the tabs stand side by side" % (width, offset))
    for width, offset in ((840, 5), (840, 0), (1000, 5)):
        game.do("BetterGreatVaultDB.fontSize = %d W.BGV.Utils.ApplyFontSize() W.BGV.LootTable.ShowDatabase() BetterGreatVaultLootTable:SetWidth(%d) W.BGV.LootTable.RefreshStyle()" % (offset, width)).run(1)
        spot = game.get("{W.Rect(Tab('characters'))}")
        button = game.get("""(function()
            local found
            Walk(BetterGreatVaultLootTable, function(frame)
                if frame.GetFontString and frame:IsVisible() and (frame:GetTop() or 0) > BetterGreatVaultLootTable:GetTop() - 12 then found = frame end
            end)
            return { W.Rect(found) }
        end)()""")
        check(spot[2] <= button[1], "%d wide, text %+d: the tabs keep clear of the button on the right: %s, %s" % (width, offset, spot[2], button[1]))
    clean(game, "all sizes")

    # --- the settings act on the open page at once
    game = Game()
    game.do("BetterGreatVault_OnBinding('settings')").run(0.5).do("SettingsPanel:Hide() W.BGV.LootTable.ShowCharacters()").run(0.5)
    for label, name, listed in (("Only max-level characters", "Youngling", False), ("Track this character", "Tester", True)):
        check((name in game.names()) == listed, label + ": before")
        game.do("Option('%s')" % label)
        check((name in game.names()) != listed, label + ": a click, and the open page shows it")
        game.do("Option('%s')" % label)
        check((name in game.names()) == listed, label + ": and again")
    clean(game, "settings beside the page")

    # --- the window's narrowest width follows the text, so that an item's name keeps clear of its level
    game = Game()
    game.do("""Least = 840
        W.BGV.LootTable.Show()
        BetterGreatVaultLootTable.SetResizeBounds = function(_, width) Least = width end
        BetterGreatVaultLootTable:SetWidth(840)
        function Crowded()
            local crowded, seen = 0, 0
            Walk(BetterGreatVaultLootTable, function(row)
                if row.bgvKind == "item" and row:IsVisible() then
                    seen = seen + 1
                    if row.name:GetRight() > row.level:GetLeft() then crowded = crowded + 1 end
                end
            end)
            return { crowded, seen }
        end""").run(1)
    for offset in (0, 2, 5, 0):
        game.do("BetterGreatVaultDB.fontSize = %d W.BGV.Utils.ApplyFontSize() W.BGV.LootTable.RefreshStyle()" % offset).run(1)
        crowded, seen = game.get("Crowded()").values()
        check(seen > 0 and crowded == 0, "narrowed, then text %+d: %d of %d names run into their levels" % (offset, crowded, seen))
        check((game.get("Least") > 840) == (offset > 0), "text %+d: the window goes down to %s" % (offset, game.get("Least")))
        check(game.get("BetterGreatVaultLootTable:GetWidth()") >= game.get("Least"), "and is no narrower")
    clean(game, "a narrow window")

    # --- in every language, the tabs and the columns' names are there
    for language in sorted(re.findall(r"^Locales[\\/](\w+)\.lua", whole_test.read(os.path.join(whole_test.ROOT, "BetterGreatVault.toc")), re.M)):
        if language in ("Locales", "Settings"):
            continue
        game = Game("BetterGreatVaultCharDB = { language = '%s' }" % language)
        game.do("W.BGV.LootTable.ShowCharacters()").run(0.5)
        check(len(game.names()) == 7, language + ": the page shows")
        clean(game, language)

    print("characters page: %d checks" % passed[0])
    if fails:
        print("%d FAILED" % len(fails))
        return 1
    print("characters page checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
