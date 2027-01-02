# ForeverLock

![ForeverLock in combat](media/1-everything-in-one-fight.jpg)

A warlock helper for **World of Warcraft: Forever** (client 1.60.1).

WoW Forever hides most combat data from addons. ForeverLock uses the client's own aura containers and duration objects: the game draws auras and timers itself, and the addon never has to read hidden values.

## Features

- **Missing DoT plate**: one icon per DoT on your current target. Missing DoTs are red, active ones are bright with a timer and fade out as they run down.
  - Curses (Elements, Recklessness, Weakness, Tongues, Exhaustion) share one icon, and so do the banes (Agony, Doom, Havoc).
  - The DoT set follows your spec (Affliction, Demonology, Destruction), detected automatically or set by hand.
- **DoT list (multi-target)**: every enemy you put a DoT on gets a compact card: your DoT timers on top, its health bar below. Missing DoTs turn red, the row stays when the DoTs run out and disappears when the enemy dies. Resize it in Edit Mode by dragging its bottom-right corner; the list scrolls with the mouse wheel. Works best with enemy nameplates on.
- **Cooldown plate**: class cooldowns | racials | on-use trinkets, with separators between the groups.
- **Proc alert**: a large glowing icon while Nightfall (Shadow Trance) is up. Other procs can be added by spell ID.
- **Range plate**: one chip per spell range you have (for example 20y / 30y), green in range and red out of range.
- **GCD bar**, a blue **mana bar** and a green **health bar**, each with percentage and each its own frame.
- **Stone plate**: Soulstone, Healthstone, Firestone and Spellstone, each with a CREATE and a USE button, separated by lines. USE puts the Soulstone on your friendly target (or yourself) and applies Firestone / Spellstone straight to your equipped main-hand weapon. Stone count, cooldown and weapon imbue time (minutes, seconds in the last minute). The Healthstone CREATE button shows how many you can make, and CREATE buttons grey out when you have no Soul Shard.
- **Demon plate**: one summon button for every demon you have learned, with the number you can still summon (Soul Shards, Infernal Stones, Demonic Figurines). Grey when you have none left, green border on the demon that is out.
- **Summon messages**: casting Ritual of Summoning posts your own message to raid/party/instance chat and whispers the player you summon. `%t` = that player, `%p` = you, `%z` = zone.
- **Per-plate visibility**: every plate can be set to Always, In combat (or enemy targeted) or Hidden. The DoT and range plates only show with an enemy target. Single spells, stones and demons can be switched off. Text above and below the stone and demon buttons is optional (off by default).
- Every frame can be moved in **Edit Mode** or with `/fl move`.
- A tabbed **settings window** (`/fl`, the addon compartment button, or Options > AddOns).

## Commands

| Command | What it does |
|---|---|
| `/fl` | Open the settings window |
| `/fl help` | List all commands |
| `/fl move` | Unlock / lock the frames |
| `/fl spec auto\|aff\|demo\|destro` | Choose the DoT set |
| `/fl toggle <name>` | Turn a single icon, stone or demon on or off |
| `/fl show <plate> always\|combat\|hidden` | Set when a plate is shown |
| `/fl summon` | Print the summon messages without sending them |
| `/fl proc add <spellID> <LABEL>` | Add a proc to the proc alert |
| `/fl ids` | Print your buffs and your debuffs on the target with spell IDs (out of combat) |
| `/fl reset` | Reset all settings and positions |

## Installation

Copy the `ForeverLock` folder to `World of Warcraft/_forever_/Interface/AddOns/` and restart the game.

## Known limits

- Some combat values (exact mana, the opacity fade on DoTs) can be hidden by the client in some situations. ForeverLock then falls back to what the game still shows: the bar keeps filling, and DoTs show a cooldown swipe instead of the fade.
- Clickable buttons (stone and demon plates) can only be moved or changed out of combat. That is a rule of the game.
- The DoT list finds enemies again through your target, focus, mouseover and nameplates. An enemy without a nameplate is shown dimmed until it is back in sight. Rows can't be clicked to target, because the game doesn't allow changing click targets in combat.

## Credits

Spell rank IDs for WoW Forever come from talentsforever.com (https://talentsforever.com), licensed under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/).

## License

MIT, see `LICENSE`.
