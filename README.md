# L4D2

Plugins and scripts for running a Left 4 Dead 2 dedicated server.

| Folder | What's in it |
|---|---|
| [`plugins/`](plugins) | SourceMod plugins that run inside the game server. One folder per plugin, each with its own README. |
| [`server-scripts/`](server-scripts) | Shell scripts that run on the Linux machine, such as installing the server. |
| [`archive/`](archive) | Old projects kept for reference. Not maintained. |

## Plugins

| Plugin | What it does |
|---|---|
| [survivor_chat_select](plugins/survivor_chat_select) | Lets players pick their survivor by chat or menu, remembers the choice, and logs gear changes to help track down lost weapons. |

## Adding a plugin

Create `plugins/PLUGIN_NAME/` with a README, and use the same folder names SourceMod uses so files are easy to place:

- `scripting/` - source code (`.sp`)
- `cfg/sourcemod/` - settings
- `gamedata/`, `translations/` - only if the plugin needs them
