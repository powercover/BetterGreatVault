# Better Great Vault 1.2.0

- **The vault plays what changed.** Open the Great Vault after a run, and what's new plays once: each
  count goes up from where you last saw it as the slot's frame lights up, and the slot you earned
  unlocks in front of you. When the last of the nine opens, two lights run down the vault's frame.
  `/bgv replay` plays the week again.
- **All your characters in one list.** The loot table has a **Characters** tab (or `/bgv alts`): every
  character's nine slots with their item levels, rewards waiting to be collected, and when you last
  played it. A character joins the list once you log in to it. The minimap popup says how many have
  rewards waiting.
- **An S-tier reward lands with a flash, rays and sparks** on reward day. Every other item lands as
  before.
- **Next step covers raids too,** with the exact item level the vault would give for the next
  difficulty.
- **Three more opening styles** for everyone: Titan Lock, Mosaic and Steel Iris.
- **Smaller touches:** loot table rows that slide in, a minimap button that makes one turn when a
  slot unlocks, and a reward reveal that starts without a hitch. Whatever moves can be turned off in
  the settings.
- **Ready for patch 12.2 and Season 3.** No longer shows as out of date on 12.1.7, and won't on
  12.2. When a new season starts, last season's Best-in-Slot tiers and world gear hide instead of
  misleading you.
- **Best-in-Slot tiers** read again from Wowhead's guides for patch 12.1.7.
- **Fixed:**
  - after you chose a reward, the vault opened again without its slots' text and tooltips until you
    reloaded;
  - raid slots earned in a Mythic lair, or on the World difficulty, now show the right difficulty,
    item level and loot;
  - square edges showed behind the slots' cut corners, with GW2 UI and, while reward day's rewards
    loaded, with EllesmereUI; last week's text could stay on the slots until then;
  - labels cut short in several languages, and columns that ran into each other in a narrow loot
    table with large text.
- **Sturdier:** if something in the addon fails, the error is kept for `/bgv debug` and never
  interrupts the game. An update that needs a full game restart, like this one, says so in chat.
