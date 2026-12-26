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
| [`rdt-fallback.sh`](rdt-fallback.sh) | `*/5 * * * *` | If Real-Debrid still hasn't cached an rdtclient grab after 15 min, removes it from rdtclient and pushes the same release to the seedbox's qBittorrent through Radarr/Sonarr, so the arrs keep tracking it. `DRY_RUN=1` only prints. | Radarr/Sonarr API keys + URLs |
| [`seedbox-pull.sh`](seedbox-pull.sh) | `*/2 * * * *` | rclone-moves finished seedbox torrents (radarr/sonarr categories) into `rdtdownloads/sync`, holds back partly pulled folders, fixes permissions for the arrs and cleans up copies after 7 days. | Seedbox rclone path |
| [`heartbeats.sh`](heartbeats.sh) | your choice, e.g. every 5 min | Sends Uptime Kuma push heartbeats per container: UP if the container runs and its port answers, DOWN otherwise. | Uptime Kuma URL + push tokens |
| [`consolidate-media.sh`](consolidate-media.sh) | manual | Rebalances the Media share across ZFS pools (`media_a`–`media_d`): fills a/b with movies to 85%, keeps Radarr collections together, Anime on c, TV/K-Dramas/new downloads on d (≤75%). Dry run by default; `--refresh` refreshes Radarr first, `--run` moves files. | No (reads Radarr's key from its config.xml) |
| [`twitch-drops-miner-watchdog.sh`](twitch-drops-miner-watchdog.sh) | `*/15 * * * *` | Restarts twitch-drops-miner if Docker marks it unhealthy or it crashed/OOM'd, leaves it alone if you stopped it, gives up after 3 restarts in a row. Sends Unraid notifications. | No |
| [`twitchdrop-startup.sh`](twitchdrop-startup.sh) | `30 5,17 * * *` | Restarts twitch-drops-miner every 12h so it can't stay stuck at 100% CPU. Skips it if it's stopped. | No |
| [`usb-sleep.sh`](usb-sleep.sh) | At array start | Enables USB autosuspend for the controllers and the Unraid boot stick so they can sleep. | No |
| [`realtek-aspm.sh`](realtek-aspm.sh) | At array start | Enables ASPM L1 on a Realtek RTL8111H NIC (saves ~3 W). Change the PCI address to yours. | No |
| [`dockerstart.sh`](dockerstart.sh) | your choice | Starts each listed container if it isn't running. | No |
| [`dockerstop.sh`](dockerstop.sh) | your choice | Stops each listed container if it's running. | No |

## Why I made each one

**realtek-aspm** (Dec 2026): I was trying to get my server's idle power down. The onboard Realtek NIC's in-kernel driver leaves ASPM off, which held the whole system in a shallow power state. Turning on L1 by hand dropped idle from about 19 W to 16.5 W. The out-of-tree driver that might have done better broke networking, so this script reapplies the tweak at every array start.

**usb-sleep** (Dec 2026): Same power-saving push. Unraid stops the USB controller and the boot stick from ever suspending, and powertop doesn't spot it, so the USB controller never slept. I tested the fix for two days with no errors before making it permanent with this script.

**twitchdrop-startup** (Dec 2026): twitch-drops-miner would creep up to 100% of a CPU core after about 15 hours of uptime, with nothing in its logs. That wasted power and kept the CPU awake. A restart twice a day (05:30 after Plex maintenance and 17:30 before the evening) keeps it in check.

**arr-manual-import** (Dec 2026): Sometimes I grab a file myself and want Radarr/Sonarr to import it without clicking through Manual Import. Scanning the drop folder itself fails because the app reads the folder name as the release name, so this script points the import at each item separately, waits for it to finish and logs the result.

**rdt-fallback** (Dec 2026): Real-Debrid is instant for torrents it already has cached, but for anything it doesn't, rdtclient just sits there while Real-Debrid downloads it slowly. This spots grabs stuck under 50% after 15 min and hands them to the seedbox instead, which seeds and downloads them properly, with Radarr/Sonarr still tracking the import.

**seedbox-pull** (Dec 2026): Some downloads finish on my seedbox, not at home. This pulls finished torrents down with rclone so the arrs can import them, without breaking seeding (the seedbox keeps its own copy until its seeding goals are met). It went through several versions to handle folders that were only partly pulled, permissions for the arrs, and cleaning up afterwards.

**consolidate-media** (Dec 2026): After switching the library to x265, my media pools were unevenly filled and new downloads all landed on one drive. This rebalances them: movies packed onto two pools, Radarr collections kept on one pool, Anime on a third, and TV plus new downloads on the big drive. It only moves files between pools, so the /mnt/user/Media path stays the same and Plex and the arrs don't notice.

**twitch-drops-miner-watchdog** (Dec 2026): The twice-a-day restart doesn't catch the miner going unhealthy or crashing in between. This checks every 15 min, restarts it only when something's actually wrong, leaves it alone if I stopped it on purpose, and stops trying after 3 failed restarts so it can't loop.

**heartbeats** (2025): My Uptime Kuma runs off-site, so it can't see inside my home network. This script pushes a heartbeat for each important container from the inside. If the server or the internet goes down, the pushes stop and Kuma alerts me.

**dockerstart / dockerstop** (2025): Simple scheduled start/stop of containers I don't need running all the time.

See [CHANGELOG.md](CHANGELOG.md) for what changed and when.
