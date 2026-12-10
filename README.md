# NameplateSCT-Octo (beta)

Floating combat text over enemy nameplates for **Turtle WoW / OctoWoW (1.12.1)**.

- Damage, DoTs, totems, heals, misses and overkill pop up over the mob you hit
- Damage taken scrolls in its own column; auras, mana and health you gain (heals, potions, bandages) scroll in a second one, so nothing stacks
- Crits bigger, small hits smaller, spell and weapon icons, colorblind-friendly colors (cyan = you, orange = totems)
- Hides Blizzard's combat text and restores it on logout
- One `.lua` and one `.toc`, no libraries

## Status

Beta. First coded by **Meta AI** (meta.ai), then rewritten and extended by **Claude** (AI), directed by the maintainer's prompts and tested in-game on a **Shaman only**. Other classes are untested. Nobody has reviewed the code line by line, so expect rough edges. Forks and fixes are welcome.

## Requirements

A 1.12.1 client with VanillaFixes, **SuperWoW** and **ClassicAPI**. Nampower and UnitXP are optional. Without SuperWoW and ClassicAPI the addon falls back to chat-line parsing, which is less accurate for same-name mobs and totems.

## Install

Delete any old `NameplateSCT-Octo` folder, drop the new one into `Interface/AddOns`, and restart the game. Type `/nsct` for commands, or left-click the minimap button (Cleave icon) for the menu. Right-click it to toggle Personal.

## Commands

Everything also works as `/nameplatesct`. `on/off` is optional; leaving it out toggles the setting.

| Command | What it does |
| --- | --- |
| `/nsct test` | Shows sample numbers, including the scroll columns |
| `/nsct size 20` | Font size of the damage numbers over nameplates |
| `/nsct size in 22` | Font size of the incoming damage column |
| `/nsct size aura 16` | Font size of the aura, mana and health-gained column |
| `/nsct heals`, `dots`, `overkill`, `misses`, `pet`, `icon` `on/off` | Turns each number type on or off |
| `/nsct personal on/off` | Shows incoming damage and misses |
| `/nsct scroll on/off` | Scrolling columns, or text over your character |
| `/nsct area left/right/center` | Moves the damage-taken column (the other column goes opposite) |
| `/nsct area X Y` | Exact position, e.g. `/nsct area -300 -60` |
| `/nsct auras on/off`, `/nsct mana on/off` | Aura and mana popups (`/nsct heals` also controls health you gain) |
| `/nsct blizz hide/show` | Hides or restores Blizzard's combat text |
| `/nsct debug` | Prints what the addon sees |
| `/nsct guid` | Shows whether nameplate GUIDs match the combat log |
| `/nsct errors`, `/nsct errors clear` | Lists or clears caught Lua errors from all addons |

## Reporting bugs

Include the output of `/nsct errors`. For wrong-plate numbers also include `/nsct guid`, and for missing numbers turn on `/nsct debug` and copy the lines it prints.

## Known gaps (good first contributions)

1. Test and fix other classes (Mage, Warrior, Rogue, Priest and so on).
2. Settings: colors, font, animation, number position. Colorblind-safe presets.
3. Per-character settings (currently one saved setup per account).
4. More icons and class-specific spells; check stances, combo points and hunter pets.
5. Non-English clients (chat parsing assumes English).
6. Heals on other players, overheal and absorbs.
7. Other players' totems can show their damage (the combat log does not say whose totem it is).
8. Draggable scroll columns.
9. Class-specific popups (procs, execute ranges, combo points).
10. Not tested together with MSBT; disable MSBT while using this addon.

## Known Issues

- **Overkill:** Overkill only shows in `/nsct test`. In real combat on 1.12, ClassicAPI does not send overkill data, so nothing will show. This is a 1.12 limitation, not a bug.
- **Requires ClassicAPI + SuperWoW:** This addon will not work without ClassicAPI (for combat log) and SuperWoW (for nameplate GUIDs). Install those first.

## Credits

Original addon can be found here: https://www.curseforge.com/wow/addons/nameplate-scrolling-combat-text

Credits to original authors: **mpstark**, **Justwait**.

- **Original addon:** Nameplate Scrolling Combat Text by mpstark and Justwait.
- **WotLK 3.3.5a version:** [NameplateSCT_WoTLK](https://github.com/bkader/NameplateSCT_WoTLK) by **bkader** (MIT license), which this addon is based on.
- **First coder of this 1.12 version:** **Meta AI** (meta.ai).
- **Rewrite, fixes and new features:** **Claude** (AI, Anthropic), from the maintainer's prompts and in-game testing.

## License

MIT, see `LICENSE`. The copyright lines there cover bkader's WotLK version and this project's contributors. The original retail addon has its own license on its CurseForge page; check it before reusing code from there.
