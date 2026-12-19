#!/bin/bash
#description=v2.5, Every 2 min: rclone pulls finished seedbox torrents into rdtdownloads/sync for the arrs
# seedbox-pull v2.5 (User Script on obsidian, custom */2 * * * *). See CHANGELOG.md.
# Seedbox rclone remote/path comes from the .env file (see .env.example).
exec 9>/tmp/seedbox-pull.lock; flock -n 9 || exit 0
ENV_FILE="${ENV_FILE:-/boot/config/plugins/user.scripts/kliveUserScripts.env}"
[ -f "$ENV_FILE" ] && . "$ENV_FILE"
SRC="${SEEDBOX_SRC:?SEEDBOX_SRC not set, add it to $ENV_FILE}"   # e.g. remote:/home/USER/downloads/qbittorrent/.import
SYNC="/mnt/user/rdtdownloads/sync"
IN="$SYNC/.incoming"
LOG="/mnt/user/rdtdownloads/seedbox-pull.log"   # history, kept on the share
mkdir -p "$IN"
log()      { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
fixperms() { chown -R nobody:users "$1"; chmod -R u+rwX,g+rwX,o+rX "$1"; }  # arrs run as nobody:users

# 1) pull everything that's finished (files untouched for 1 min) from both categories
ok=1; PENDING=""
for c in radarr sonarr; do
  rclone move "$SRC/$c" "$IN" \
    --min-age 1m --transfers 4 --multi-thread-streams 4 \
    --delete-empty-src-dirs --log-level INFO --log-file "$LOG" --stats-one-line || ok=0
  # anything still on the seedbox wasn't fully pulled yet (e.g. a big file still being written)
  PENDING+=$(rclone lsf "$SRC/$c" --max-depth 1 2>/dev/null | sed 's:/$::')$'\n'
done
[ "$ok" = 1 ] || { log "rclone reported an error; nothing handed over this run"; exit 1; }

# 2) hand complete items to the arrs
for item in "$IN"/*; do
  [ -e "$item" ] || continue
  name=$(basename "$item"); dest="$SYNC/$name"
  if grep -qxF -- "$name" <<<"$PENDING"; then
    log "held back, rest still on seedbox: $name"; continue
  fi
  fixperms "$item"
  if [ -d "$item" ] && [ -d "$dest" ]; then
    # an earlier run already handed over part of this folder: merge the rest in
    (cd "$item" && find . -type f) | while IFS= read -r f; do
      mkdir -p "$dest/$(dirname "$f")" && mv -f "$item/$f" "$dest/$f"
    done
    find "$item" -depth -type d -empty -delete
    fixperms "$dest"
    log "merged into existing folder: $name"
  else
    mv -f -T "$item" "$dest" && log "handed to arrs: $name"
  fi
done

# 3) fix anything in sync still not owned by nobody (cheap: only recent items live here)
find "$SYNC" -mindepth 1 -maxdepth 1 ! -name .incoming ! -name .stfolder ! -user nobody \
  -exec chown -R nobody:users {} + -exec chmod -R u+rwX,g+rwX,o+rX {} +
# 4) imported copies no longer needed 7 days after arrival (ctime = arrival on Unraid)
find "$SYNC" -mindepth 1 -maxdepth 1 ! -name .incoming ! -name .stfolder -ctime +7 -exec rm -rf {} +
