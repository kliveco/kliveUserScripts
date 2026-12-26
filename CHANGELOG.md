# Changelog

Newest first. Dates are when each script was first made or changed on my Unraid server (obsidian),
taken from my homelab notes and the script files' dates on the server, not when they reached GitHub.

## 26 Dec 2026
- **Repo sync**: added `rdt-fallback.sh` with its Radarr/Sonarr keys and URLs moved to the env file.

## 19 Dec 2026
- **rdt-fallback.sh v1.0 → v1.1**: new (evening). Moves rdtclient grabs Real-Debrid hasn't cached after 15 min to the seedbox's qBittorrent. v1.1 marks the rdtclient grab failed and clears its blocklist entry so the 12h recent-grab check doesn't reject the push, and briefly monitors unmonitored films for the push.
- **Repo sync**: secrets moved out of the scripts into an untracked env file. Added `.env.example`, `.gitignore`, and a README table of what each script does.
  - `arr-manual-import.sh`: Radarr/Sonarr keys and URLs now read from the env file (URLs default to localhost).
  - `seedbox-pull.sh`: seedbox rclone source now read from `SEEDBOX_SRC`.
  - `heartbeats.sh` (v1.1): push URLs built from `KUMA_URL` + per-service tokens; services with no token are skipped.
- **twitch-drops-miner-watchdog.sh v1.0**: new. Restarts twitch-drops-miner when unhealthy or crashed, gives up after 3 restarts in a row.
- **consolidate-media.sh v1.0 → v1.6**: new, then reworked the same day: Radarr collections kept together, pool sizes read from `zfs list`, `--refresh`/`--run` flags, the a/b/c/d pool layout, and split collections joined.

## 16–17 Dec 2026
- **seedbox-pull.sh v1 → v2.5**: new. rclone pulls finished seedbox torrents into `rdtdownloads/sync` every 2 min, holds back partly pulled folders, fixes permissions for the arrs, merges partly handed-over folders, keeps a history log and clears copies after 7 days. Last change on the server 17 Dec.

## 6 Dec 2026
- **arr-manual-import.sh v1.0**: new. Imports manual drops in `rdtdownloads/manual/movies` and `/tv` into Radarr/Sonarr every 15 min.

## 4 Dec 2026
- **usb-sleep.sh v1.0**: new. Made the USB autosuspend tweak permanent after two days of testing with no errors.

## 2 Dec 2026
- **realtek-aspm.sh v1.0**: new. Enables ASPM L1 on the Realtek NIC at array start (~3 W saved).
- **twitchdrop-startup.sh v1.0**: new. Restarts twitch-drops-miner at 05:30 and 17:30 so it can't stay stuck at 100% CPU.

## 15 Jun 2026
- **heartbeats.sh**: services on the server changed to homebridge, rdt-client and syncthing (published to GitHub on 19 Dec 2026).

## 5 May 2025
- **heartbeats.sh v1.0**, **dockerstart.sh**, **dockerstop.sh**: first published.
