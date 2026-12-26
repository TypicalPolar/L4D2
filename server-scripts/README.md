# Server scripts

These run on the Linux machine, not inside the game.

| Script | What it does |
|---|---|
| `setup-l4d2-dedicated.sh` | Installs SteamCMD, the L4D2 dedicated server, Metamod and SourceMod on Ubuntu. It also creates `start_l4d2.sh`, `update_l4d2.sh` and `backup_l4d2.sh` in the folder you run it from. |

Run it as the normal user who will operate the server, not as root. It asks for `sudo` when needed.

```bash
bash setup-l4d2-dedicated.sh
```

Note: the generated backup script names its files `.zip`, but they are `tar.gz` archives. Extract them with `tar -xzf`.
