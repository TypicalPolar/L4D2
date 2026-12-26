# Survivor Chat Select 2.0.0

Lets players choose their survivor by chat or menu, and remembers the choice.

**Status:** tested with bots only. Not yet tested with real players, including gear carried between chapters and how weapons look on screen.

## Commands

| Command | Who | What it does |
|---|---|---|
| `!csm` | Everyone (can be limited to admins) | Opens the character menu |
| `!nick` `!rochelle` `!coach` `!ellis` `!bill` `!zoey` `!francis` `!louis` | Everyone | Switches to that survivor. The first letter also works, such as `!n`. |
| `!csc` or `!scs` | Root admins | Changes another player's survivor |
| `!scs_gear` | Root admins | Writes everyone's current gear to the log |

Players can't switch while down, hanging, pinned, getting up, healing, reloading, throwing or carrying something.

## Requirements

- Left 4 Dead 2 with SourceMod 1.12
- [left4dhooks](https://github.com/SilvDev/Left4DHooks) (built and tested with 1.176)

## Install

1. Compile `scripting/survivor_chat_select.sp`. The left4dhooks include files must be in SourceMod's `scripting/include` folder.
2. Copy `survivor_chat_select.smx` to `addons/sourcemod/plugins/`. Remove any other version of this plugin first.
3. Optional: copy `cfg/sourcemod/l4dscs.cfg` to the server's `cfg/sourcemod/`. Without it, the plugin creates one with the same defaults.
4. Restart the server or change the map.

The settings file and saved characters are compatible with version 1.6.1.

## Gear log

The plugin writes `addons/sourcemod/logs/scs_gear_DATE.log`, which shows each survivor's gear around chapter changes. If a primary weapon disappears without being dropped, it writes a line starting with `ALERT`. Turn it off with `l4d_scs_log 0`.

The log contains player names. Remove them before sharing it.

## Changes from 1.6.x

- When weapons are refreshed after a switch, the original is deleted only after its copy is confirmed in the player's hands. If anything fails, the original is put back.
- The remembered character is applied after the game finishes restoring gear, and only if it is different.
- Switching is blocked in situations where it could interrupt something.
- Gear logging was added.

## Testing

`tests/scs_test.inc` adds a server command that runs the bot tests. It needs the `l4d_CreateSurvivorBot` plugin. Use it only on a private test server:

```bash
spcomp64 scripting/survivor_chat_select.sp SCS_TEST=1 -i include -i tests -o test.smx
```

## Credits

Based on Survivor Chat Character Select Menu 1.6.4 by mi123645, DeathChaos25, Cookie, Merudo and Huckster ([AlliedModders thread](https://forums.alliedmods.net/showthread.php?t=107121)). Get-up animation table by LuxLuma, via umlka's version.
