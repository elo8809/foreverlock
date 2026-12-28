# ForeverLock

![ForeverLock in combat](media/screenshot.jpg)

A warlock helper for **World of Warcraft: Forever** (client 1.60.1).

WoW Forever hides most combat data from addons, so the usual WeakAuras setups no longer work. ForeverLock uses the client's own aura containers and duration objects: the game draws auras and timers itself, and the addon never has to read hidden values.

## Features

- **Missing DoT plate**: one icon per DoT on your current target. Missing DoTs are red, active ones are bright with a timer and fade out as they run down.
  - Curses (Elements, Recklessness, Weakness, Tongues, Exhaustion) share one icon, and so do the banes (Agony, Doom, Havoc).
  - The DoT set follows your spec (Affliction, Demonology, Destruction), detected automatically or set by hand.
- **Cooldown plate**: class cooldowns | racials (including Eureka!) | on-use trinkets, with separators between the groups.
- **Proc alert**: a large glowing icon while Nightfall (Shadow Trance) is up. Other procs can be added by spell ID.
- **Range plate**: one chip per spell range you have (for example 20y / 30y), green in range and red out of range.
- **GCD bar** and a blue **mana bar** with percentage.
- **Soulstone plate**: click to create a Soulstone, click to put it on your friendly target (or on yourself), with cooldown and stone count.
- Every frame can be moved in **Edit Mode** or with `/fl move`.
- A **settings window** (`/fl`, the addon compartment button, or Options > AddOns) with toggles, sizes and scale.

## Commands

| Command | What it does |
|---|---|
| `/fl` | Open the settings window |
| `/fl help` | List all commands |
| `/fl move` | Unlock / lock the frames |
| `/fl spec auto\|aff\|demo\|destro` | Choose the DoT set |
| `/fl toggle <name>` | Turn a single icon or plate on or off |
| `/fl proc add <spellID> <LABEL>` | Add a proc to the proc alert |
| `/fl ids` | Print your buffs and your debuffs on the target with spell IDs (out of combat) |
| `/fl reset` | Reset all settings and positions |

## Installation

Copy the `ForeverLock` folder to `World of Warcraft/_forever_/Interface/AddOns/` and restart the game.

## Known limits

- Some combat values (exact mana, the opacity fade on DoTs) can be hidden by the client in some situations. ForeverLock then falls back to what the game still shows: the bar keeps filling, and DoTs show a cooldown swipe instead of the fade.
- Clickable buttons (Soulstone plate) can only be moved or changed out of combat. That is a rule of the game.

## Credits

Spell rank IDs for WoW Forever come from talentsforever.com (https://talentsforever.com), licensed under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/).

## License

MIT, see `LICENSE`.
