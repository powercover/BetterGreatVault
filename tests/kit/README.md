# Test kit

Offline checks for the addon, on WoW's own Lua (5.1, through lupa). Nothing here ships: `.pkgmeta`
leaves `tests/` out of the release zip.

```
pip install lupa
python suite.py            # every check, in parallel; logs in suite_logs/
python suite.py --both     # also on Lua 5.5
python suite.py --only ui_smoke,lua51_lint
```

What runs:

- `lua51_lint.py`: compiles every file on Lua 5.1, fails on WoW's limits (200 locals, 60 upvalues
  per function) and on global writes; new global reads are compared with `lua51_globals.txt`
  (`--update` rewrites it, from a clean checkout).
- `forward_lint.py`, `locale_keys.py`, `locale_glyphs.py`: calls before definitions, translation keys
  and placeholders, characters the game's fonts can't draw (reads the game's font cache).
- `fits_test.py`: every text in the addon's windows fits, in every language, at the normal text size.
- `*_smoke.lua`: the UI driven like a player against mocked frames (`run51.py` runs them on 5.1);
  `characters_smoke.lua` is the weekly record of a character and what other characters read of it.
- `claim_reel_test.py`, `raid_ceiling_test.py`, `raid_step_test.py`, `lair_test.py` and
  `../scenarios.py`, `../run.py`: the loot logic against the Encounter Journal model in `../`.
- `whole_test.py`: the whole addon, loaded in the TOC's order, through a player's evening (logging in,
  every window, the other characters, a loading screen, reward day, a new season) without one Lua
  error, and nothing left running after it; a week that turns while the player is on; and an update
  with only a reload after it, from every release (by its git tag), where the game doesn't load the
  new files. The suite also runs it with `--faults`: each evening with one game function missing,
  failing or answering nonsense, where no error may reach the player.
- `changes_test.py`: what changed since the last visit (counts and their light, unlocks, all nine
  slots), on Blizzard's vault and on it as ElvUI, EllesmereUI, GW2 UI and NDui leave it (`skins.lua`:
  stand-ins written from what those addons do, none of their code).
- `corners_test.py`: the corners of every slot, in every frame of what can happen to it, on all of
  those: nothing square behind a card with cut corners, no gold line in the wrong shape.
- `characters_page_test.py`: the loot table's Characters tab, its rows, menus and tooltips, and that
  nothing overlaps at any window width and text size.
- `version_watch_test.py`: the daily check below, against made-up answers from Blizzard's servers.

Before a release, and when Blizzard patches the game or the test realm:

- `compat_check.py --fetch`: everything the addon asks of the game (functions, events, widget
  methods, art, Blizzard's own frames) looked up in the live game's and the test realm's data, what
  changed between the two, and whether the TOC lists both versions. It downloads Blizzard's interface
  code into `client_data/` (never committed; about 150 MB unpacked); without `--fetch` it uses what's
  there.
- `whole_test.py --costs`: the addon's own work per frame and per event, counted in Lua
  instructions, to compare before and after a change (`BGV_ROOT` points it at another copy).
- `whole_test.py --faults --caught` lists the errors the addon caught and kept to itself.
- `version_watch.py`: which versions Blizzard's servers hand out, against the TOC. GitHub runs it every
  day (`.github/workflows/game-version.yml`) and opens an issue when one is missing.

Tools:

- `deploy.py`: copies the addon into the game's AddOns folder as the release zip holds it.
- `bump_version.py OLD NEW`: the version in the TOC, `Core.lua` and the README badge.
- `bis/`: the Best-in-Slot refresh. Fetch the 40 Wowhead guides into `bis/markup.txt` (the in-game
  browser's fetch; see the steps in the project notes), check them with `parse.py -v`, then
  `make_bis.py PATCH BUILD SEASON` writes `Bis.lua`.
- `render/`: pictures without the game, from the addon's own code and art; needs numpy and Pillow,
  videos ffmpeg.
  - `render_case.py titan --video`: an opening style, as a sheet of moments or a video.
  - `render_ui.py vault,popup,characters --lang deDE --skin gw2`: the addon's windows, in any language,
    the vault also as other addons leave it. `geometry.lua` gives `whole.lua`'s game real positions
    and sizes. Letter widths are close to the game's, not exact.
  - `make_extras_media.py` and `make_moment_media.py`: the art of the styles in `CaseExtras.lua`, and of
    the S-tier landing and the unlocking slot.
- `edits.py`: exact-match edits that keep a file's CRLF line endings.
