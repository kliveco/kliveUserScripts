# Changelog

## 19 Dec 2026
- **Secrets moved out of the scripts.** API keys, Uptime Kuma push tokens and the seedbox path now come from an untracked env file. Added `.env.example` and `.gitignore`.
- **arr-manual-import.sh v1.0**: added. Radarr/Sonarr keys and URLs read from the env file (URLs default to localhost).
- **seedbox-pull.sh v2.5**: added. Seedbox rclone source read from `SEEDBOX_SRC`.
- **heartbeats.sh v1.1**: updated to the version running on the server (homebridge, rdt-client, syncthing). Push URLs built from `KUMA_URL` + per-service tokens; services with no token are skipped.
- **consolidate-media.sh v1.6**: added.
- **twitch-drops-miner-watchdog.sh v1.0**: added.
- **twitchdrop-startup.sh v1.0**: added.
- **usb-sleep.sh v1.0**: added.
- **realtek-aspm.sh v1.0**: added.
- README: table of what each script does, its schedule and what it needs.

## 2025
- heartbeats.sh, dockerstart.sh, dockerstop.sh first published.
