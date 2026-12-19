# My Unraid User Scripts

Scripts I run on my Unraid server through the [User Scripts](https://forums.unraid.net/topic/48286-plugin-ca-user-scripts/) plugin. If you stumble across this, feel free to use them :)

## Setup

1. In User Scripts, add a new script and paste the `.sh` file in (or copy it to `/boot/config/plugins/user.scripts/scripts/<name>/script`).
2. Scripts that need API keys, tokens or hostnames read them from an env file, never from the script itself:
   ```bash
   cp .env.example /boot/config/plugins/user.scripts/kliveUserScripts.env
   chmod 600 /boot/config/plugins/user.scripts/kliveUserScripts.env
   nano /boot/config/plugins/user.scripts/kliveUserScripts.env   # fill in real values
   ```
   Set `ENV_FILE=/some/other/path` to keep it elsewhere. The real file is git-ignored.
3. Set the schedule shown in the table.

## Scripts

| Script | Schedule | What it does | Needs .env |
|---|---|---|---|
| [`arr-manual-import.sh`](arr-manual-import.sh) | `*/15 * * * *` | Imports anything dropped in `rdtdownloads/manual/movies` or `/tv` into Radarr/Sonarr (Move mode). Skips items still copying, waits for each import and logs what went in. | Radarr/Sonarr API keys + URLs |
| [`seedbox-pull.sh`](seedbox-pull.sh) | `*/2 * * * *` | rclone-moves finished seedbox torrents (radarr/sonarr categories) into `rdtdownloads/sync`, holds back partly pulled folders, fixes permissions for the arrs and cleans up copies after 7 days. | Seedbox rclone path |
| [`heartbeats.sh`](heartbeats.sh) | your choice, e.g. every 5 min | Sends Uptime Kuma push heartbeats per container: UP if the container runs and its port answers, DOWN otherwise. | Uptime Kuma URL + push tokens |
| [`consolidate-media.sh`](consolidate-media.sh) | manual | Rebalances the Media share across ZFS pools (`media_a`–`media_d`): fills a/b with movies to 85%, keeps Radarr collections together, Anime on c, TV/K-Dramas/new downloads on d (≤75%). Dry run by default; `--refresh` refreshes Radarr first, `--run` moves files. | No (reads Radarr's key from its config.xml) |
| [`twitch-drops-miner-watchdog.sh`](twitch-drops-miner-watchdog.sh) | `*/15 * * * *` | Restarts twitch-drops-miner if Docker marks it unhealthy or it crashed/OOM'd, leaves it alone if you stopped it, gives up after 3 restarts in a row. Sends Unraid notifications. | No |
| [`twitchdrop-startup.sh`](twitchdrop-startup.sh) | `30 5,17 * * *` | Restarts twitch-drops-miner every 12h so it can't stay stuck at 100% CPU. Skips it if it's stopped. | No |
| [`usb-sleep.sh`](usb-sleep.sh) | At array start | Enables USB autosuspend for the controllers and the Unraid boot stick so they can sleep. | No |
| [`realtek-aspm.sh`](realtek-aspm.sh) | At array start | Enables ASPM L1 on a Realtek RTL8111H NIC (saves ~3 W). Change the PCI address to yours. | No |
| [`dockerstart.sh`](dockerstart.sh) | your choice | Starts each listed container if it isn't running. | No |
| [`dockerstop.sh`](dockerstop.sh) | your choice | Stops each listed container if it's running. | No |

See [CHANGELOG.md](CHANGELOG.md) for what changed and when.
