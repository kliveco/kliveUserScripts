#!/bin/bash
#description=v1.1, Every 5 min: moves rdtclient grabs not cached on Real-Debrid after 15 min to seedbox qBittorrent
# rdt-fallback v1.1
# Every 5 min: moves rdtclient grabs that Real-Debrid hasn't cached to seedbox qBittorrent.
# Unraid User Script, custom schedule */5 * * * *   (needs curl + jq, both built into Unraid)
#
# How it spots "not cached": rdtclient reports Real-Debrid's own download as the first 50%
# of progress and the copy to Unraid as the second 50%. Still under 50% after WAIT_MIN
# means Real-Debrid is downloading it itself. The same release is then removed from
# rdtclient and pushed to the seedbox through the app, so Radarr/Sonarr keep tracking and
# importing it as normal.
# v1.1: Radarr/Sonarr reject a push of a release grabbed in the last 12h, so the rdtclient
# grab is now marked failed and its blocklist entry removed straight away. Unmonitored films
# are monitored for the push and set back after. Unmonitored episodes stay on rdtclient.
#
# API keys and app URLs come from the .env file (see .env.example), never from this file.
ENV_FILE="${ENV_FILE:-/boot/config/plugins/user.scripts/kliveUserScripts.env}"
[ -f "$ENV_FILE" ] && . "$ENV_FILE"
RADARR_KEY="${RADARR_API_KEY:?RADARR_API_KEY not set, add it to $ENV_FILE}"
SONARR_KEY="${SONARR_API_KEY:?SONARR_API_KEY not set, add it to $ENV_FILE}"
RADARR_URL="${RADARR_URL:-http://localhost:7878}"
SONARR_URL="${SONARR_URL:-http://localhost:8989}"
WAIT_MIN=15
RDT_NAME="rdtclient"   # download client name in both apps
QBIT_ID=3              # seedbox qBittorrent client id (same in both apps)
DRY_RUN=${DRY_RUN:-0}  # 1 = only print what it would move

exec 9>/tmp/rdt-fallback.lock
flock -n 9 || { echo "Previous run still going, skipping."; exit 0; }

fallback() {  # $1=app url  $2=api key  $3=label (radarr|sonarr)
  local url=$1 key=$2 app=$3 q inc
  [ "$app" = radarr ] && inc="includeMovie=true" || inc="includeEpisode=true&includeSeries=true"
  api() { curl -sf -X "$1" "$url/api/v3/$2" -H "X-Api-Key: $key" -H "Content-Type: application/json" ${3:+-d "$3"}; }

  q=$(api GET "queue?pageSize=500&$inc") || { echo "[$app] can't reach the app (check API key / app is up)"; return; }

  # One line per rdtclient download that is old enough and still under 50%: id list, downloadId, age, %, title
  echo "$q" | jq -r --arg rdt "$RDT_NAME" --argjson wait "$WAIT_MIN" '
    [.records[] | select(.downloadClient == $rdt and .protocol == "torrent")]
    | group_by(.downloadId)[]
    | { ids: (map(.id) | join(",")), dl: .[0].downloadId, title: .[0].title,
        mid: (.[0].movieId // 0),
        mon: (if .[0].movie then .[0].movie.monitored
              else (all(.[]; .episode.monitored == true) and .[0].series.monitored == true) end),
        age: ((now - (.[0].added | sub("\\.[0-9]+";"") | fromdateiso8601)) / 60 | floor),
        pct: (if (.[0].size // 0) > 0 then (100 * (1 - .[0].sizeleft / .[0].size) | floor) else 0 end) }
    | select(.age >= $wait and .pct < 50)
    | [.ids, .dl, .age, .pct, .mid, .mon, .title] | @tsv' |
  while IFS=$'\t' read -r ids dl age pct mid mon title; do
    if [ "$app" = sonarr ] && [ "$mon" != true ]; then
      echo "  ! [$app] episode or series unmonitored, left on rdtclient: $title"; continue; fi
    g=$(api GET "history?pageSize=5&eventType=1&downloadId=$dl" | jq -c '.records[0] // empty')
    if [ -z "$g" ]; then echo "  ! [$app] no grab history, left on rdtclient: $title"; continue; fi

    rel=$(echo "$g" | jq -c --argjson qbit "$QBIT_ID" '
      .data as $d
      | { title: .sourceTitle, protocol: "torrent", publishDate: $d.publishedDate,
          size: (($d.size // "0") | tonumber), indexerId: (($d.indexerId // "0") | tonumber),
          downloadClientId: $qbit }
      + (if ($d.downloadUrl // "") | startswith("magnet:") then {magnetUrl: $d.downloadUrl} else {downloadUrl: $d.downloadUrl} end)')

    if [ "$DRY_RUN" = 1 ]; then echo "  ~ [$app] would move ($age min, $pct%): $title"; continue; fi

    # Remove from rdtclient as failed (so the 12h recent-grab check passes), then unblock it
    src=$(echo "$g" | jq -r '.sourceTitle')
    api DELETE "queue/bulk?removeFromClient=true&blocklist=true&skipRedownload=true" \
      "{\"ids\":[${ids}]}" >/dev/null
    sleep 2
    for b in $(api GET "blocklist?pageSize=50&sortKey=date&sortDirection=descending" \
               | jq -r --arg t "$src" '.records[] | select(.sourceTitle == $t) | .id'); do
      api DELETE "blocklist/$b" >/dev/null
    done

    [ "$app" = radarr ] && [ "$mon" != true ] && \
      api PUT "movie/editor" "{\"movieIds\":[$mid],\"monitored\":true}" >/dev/null
    res=$(api POST "release/push" "$rel")
    [ "$app" = radarr ] && [ "$mon" != true ] && \
      api PUT "movie/editor" "{\"movieIds\":[$mid],\"monitored\":false}" >/dev/null
    if echo "$res" | jq -e '[if type=="array" then .[] else . end | select(.rejected != true)] | length > 0' >/dev/null 2>&1; then
      echo "  ✓ [$app] moved to seedbox ($age min on Real-Debrid, $pct%): $title"
    else
      why=$(echo "$res" | jq -r '[if type=="array" then .[] else . end | .rejections[]?] | join("; ")' 2>/dev/null)
      echo "  ✗ [$app] seedbox push failed (${why:-no answer}); next search will re-grab it: $title"
    fi
  done
}

fallback "$RADARR_URL" "$RADARR_KEY" radarr
fallback "$SONARR_URL" "$SONARR_KEY" sonarr
echo "Done $(date '+%Y-%m-%d %H:%M')"
