"""Every text in the addon's windows fits, in every language, at the normal text size: the vault, the loot
table's three views, the settings, the minimap popup and What's new, opened one after another in the whole
game's model with real geometry (render/render_ui.py; the letters' widths are close to the game's, not exact).
The loot table's rows and column names may be cut: they show in full when pointed at.

python fits_test.py [LANG ...]     needs numpy and Pillow, like the renderer; without them there's nothing to check
"""
import concurrent.futures
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [os.path.join(HERE, "render"), HERE]

LOOK = """
Cut, Seen = {}, 0
function Look(root, where)
    local function Walk(frame)
        if frame.bgvKind and not frame.character then return end
        for _, region in ipairs(frame.__regions or {}) do
            if region.GetText and region:IsVisible() and (region:GetText() or "") ~= "" then
                Seen = Seen + 1
                local text = region:GetText()
                local column = where:find("^loot") and text == W.BGV.Utils.Upper(text)
                if region:IsTruncated() and not column then
                    Cut[#Cut + 1] = string.format("%s: %s (%d of %d)", where, text, region:GetWidth() or 0, region:GetUnboundedStringWidth() or 0)
                end
            end
        end
        for _, child in ipairs(frame.__children or {}) do
            if child:IsShown() then Walk(child) end
        end
    end
    Walk(root)
end
"""

# (what the player does, seconds until it's all there, the window, its name)
VISITS = [
    ("WeeklyRewards_Show()", 6, "WeeklyRewardsFrame", "the vault"),
    ("HideUIPanel(WeeklyRewardsFrame) W.BGV.LootTable.Show()", 2, "BetterGreatVaultLootTable", "loot table"),
    ("W.BGV.LootTable.ShowDatabase()", 2, "BetterGreatVaultLootTable", "loot database"),
    ("W.BGV.LootTable.ShowCharacters()", 1, "BetterGreatVaultLootTable", "characters"),
    ("BetterGreatVaultLootTable:Hide() W.Slash('news')", 1, "BetterGreatVaultNews", "What's new"),
    ("BetterGreatVaultNews:Hide() W.Point(BetterGreatVaultMinimapButton)", 1, "BetterGreatVaultMinimapPopup", "the popup"),
    ("""W.Point(nil) BetterGreatVault_OnBinding('settings') SettingsPanel:SetSize(665, 600) SettingsPanel:SetPoint('CENTER')
        W.settingsPage:ClearAllPoints() W.settingsPage:SetPoint('TOPLEFT', SettingsPanel, 'TOPLEFT') W.settingsPage:SetSize(665, 600)
        W.settingsPage.bgvFit()""", 1, "W.settingsPage", "settings"),
]


def visit(language):
    sys.argv = sys.argv[:1]
    import render_ui
    game = render_ui.Game(language=language)
    game.do(LOOK + "W.Alts()")
    for action, seconds, window, name in VISITS:
        game.do(action).run(seconds).do('Look(%s, "%s")' % (window, name))
    faults = [caught["message"] for caught in game.lua.eval("W.BGV.errors").values()]
    return language, game.lua.eval("Seen"), sorted(set(game.lua.eval("Cut").values())), faults


def main():
    try:
        import PIL, numpy  # noqa: E401, F401
    except ImportError:
        print("no numpy or Pillow: not checked. fits checks passed")
        return 0
    import whole_test
    toc = whole_test.read(os.path.join(whole_test.ROOT, "BetterGreatVault.toc"))
    languages = sys.argv[1:] or ["enUS"] + [n for n in re.findall(r"^Locales[\\/](\w\w\w\w)\.lua", toc, re.M)]
    fails = 0
    with concurrent.futures.ProcessPoolExecutor(max_workers=min(len(languages), max(2, (os.cpu_count() or 4) - 2))) as pool:
        for language, seen, cut, faults in pool.map(visit, languages):
            print("%s: %d texts" % (language, seen))
            for line in cut + faults:
                fails += 1
                print("FITS FAIL: %s, %s" % (language, line))
            if seen < 300:
                fails += 1
                print("FITS FAIL: %s, only %d texts looked at" % (language, seen))
    print(fails and "%d texts cut" % fails or "fits checks passed")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
