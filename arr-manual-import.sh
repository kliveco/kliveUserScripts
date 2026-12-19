#!/bin/bash
#description=v1.0, Every 15 min: imports files dropped in rdtdownloads/manual/movies and /tv into Radarr/Sonarr
# arr-manual-import v1.0 (User Script on obsidian, custom */15 * * * *)
# API keys and app URLs come from the .env file (see .env.example), never from this file.
ENV_FILE="${ENV_FILE:-/boot/config/plugins/user.scripts/kliveUserScripts.env}"
[ -f "$ENV_FILE" ] && . "$ENV_FILE"
RADARR_KEY="${RADARR_API_KEY:?RADARR_API_KEY not set, add it to $ENV_FILE}"
SONARR_KEY="${SONARR_API_KEY:?SONARR_API_KEY not set, add it to $ENV_FILE}"
RADARR_URL="${RADARR_URL:-http://localhost:7878}"
SONARR_URL="${SONARR_URL:-http://localhost:8989}"
BASE="/mnt/user/rdtdownloads/manual"
shopt -s nullglob

# Don't start if the last run is still going (big batches can take a while)
exec 9>/tmp/arr-manual-import.lock
flock -n 9 || { echo "Previous run still in progress, skipping."; exit 0; }

TOTAL_FILES=0; TOTAL_BYTES=0; TOTAL_LEFT=0; TOTAL_SKIP=0

videos() {  # list video files in a file/folder (nothing if it's gone)
  find "$1" -type f \( -iname '*.mkv' -o -iname '*.mp4' -o -iname '*.avi' -o -iname '*.m4v' -o -iname '*.ts' \) 2>/dev/null
}
count() { videos "$1" | wc -l; }
bytes() { videos "$1" | tr '\n' '\0' | xargs -0 -r stat -c %s | awk '{s+=$1} END {print s+0}'; }
gb()    { awk -v b="$1" 'BEGIN {if (b >= 1e9) printf "%.2f GB", b/1e9; else printf "%.0f MB", b/1e6}'; }

scan() {  # $1=app url  $2=api key  $3=command  $4=subfolder
  local url=$1 key=$2 cmd=$3 sub=$4
  local files=0 total=0 left=0 skipped=0
  for item in "$BASE/$sub"/*; do
    name=$(basename "$item")

    # Skip anything changed in the last 2 min (still copying)
    if [ -n "$(find "$item" -mmin -2 -print -quit)" ]; then
      echo "  … [$sub] still copying, will retry: $name"
      skipped=$((skipped + 1)); continue
    fi

    n_before=$(count "$item"); b_before=$(bytes "$item")

    p="/data/manual/$sub/$name"
    p=$(printf '%s' "$p" | sed 's/\\/\\\\/g; s/"/\\"/g')
    resp=$(curl -s -X POST "$url/api/v3/command" \
      -H "X-Api-Key: $key" -H "Content-Type: application/json" \
      -d "{\"name\":\"$cmd\",\"path\":\"$p\",\"importMode\":\"Move\"}")
    id=$(printf '%s' "$resp" | grep -o '"id": *[0-9]*' | head -1 | grep -o '[0-9]*$')

    # Wait for the import to finish (up to 2 min)
    if [ -n "$id" ]; then
      for _ in $(seq 1 60); do
        st=$(curl -s "$url/api/v3/command/$id" -H "X-Api-Key: $key" \
          | grep -o '"status": *"[a-z]*"' | head -1 | grep -o '[a-z]*"$' | tr -d '"')
        [ "$st" = "completed" ] || [ "$st" = "failed" ] && break
        sleep 2
      done
    else
      echo "  ! [$sub] app didn't accept the request (check API key / app is up): $name"
    fi

    n_after=$(count "$item"); b_after=$(bytes "$item")
    n_done=$((n_before - n_after)); b_done=$((b_before - b_after))

    if [ "$n_after" -eq 0 ] && [ "$n_done" -gt 0 ]; then
      echo "  ✓ [$sub] imported $n_done file(s), $(gb "$b_done"): $name"
    elif [ "$n_done" -gt 0 ]; then
      echo "  ~ [$sub] imported $n_done, $n_after left in folder: $name"
    else
      echo "  ✗ [$sub] not imported (see Wanted → Manual Import): $name"
    fi
    files=$((files + n_done)); total=$((total + b_done)); left=$((left + n_after))
  done

  if [ $((files + left + skipped)) -gt 0 ]; then
    echo "[$sub] $files imported ($(gb "$total")), $left left in folder, $skipped still copying"
  fi
  TOTAL_FILES=$((TOTAL_FILES + files)); TOTAL_BYTES=$((TOTAL_BYTES + total)); TOTAL_LEFT=$((TOTAL_LEFT + left)); TOTAL_SKIP=$((TOTAL_SKIP + skipped))
}

LOG="/mnt/user/rdtdownloads/manual/import-log.txt"
RUN="/tmp/arr-manual-import-run.txt"

{
  scan "$RADARR_URL" "$RADARR_KEY" "DownloadedMoviesScan"   "movies"
  scan "$SONARR_URL" "$SONARR_KEY" "DownloadedEpisodesScan" "tv"

  if [ $((TOTAL_FILES + TOTAL_LEFT + TOTAL_SKIP)) -eq 0 ]; then
    echo "Nothing to import."
  else
    echo "TOTAL: $TOTAL_FILES file(s) imported, $(gb "$TOTAL_BYTES"); $TOTAL_LEFT left in folder; $TOTAL_SKIP still copying."
  fi
} > "$RUN" 2>&1

cat "$RUN"   # shows in User Scripts → Show Log

# Keep a running history on the share, only for runs that imported something
if grep -q "^TOTAL: [1-9]" "$RUN"; then
  { echo "=== $(date '+%Y-%m-%d %H:%M') ==="; cat "$RUN"; echo; } >> "$LOG"
fi
