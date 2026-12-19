#!/bin/bash
# consolidate-media-v1.6.sh (19 Dec 2026)
# Run on obsidian (terminal or User Scripts). Pool-to-pool moves only: the /mnt/user/Media path of
# every file stays the same, so Radarr/Sonarr/Plex need no re-pathing.
#
# Layout it aims for:
#   media_a -> movies, filled first (to CAP)
#   media_b -> movies, filled second (to CAP)
#   media_c -> Anime + whatever movies don't fit on a/b
#   media_d -> new downloads land here, TV Shows + K-Dramas, PCBackup (kept under D_CAP)
#
# Movies: each Radarr collection (2+ movies with files) is one unit and stays together; every other
# movie folder is its own unit. For media_a, then media_b: units already there stay, then units are
# pulled in from media_d, then media_c (largest first) until the pool reaches CAP. Units left on
# media_d go to media_c if it has room. Movies already on media_b are never moved to media_a.
# Shows: Anime -> media_c, TV Shows / K-Dramas -> media_d, whole show folders, if they fit.
#
# Args:  (none) dry run | --refresh  run Radarr Refresh Collections + Refresh Movie first | --run  move files
# Stop Sonarr before --run; stop Radarr once the log shows "Movie units:" (Radarr is only read at the start).

FILL_ORDER=(media_a media_b)
OVERFLOW=media_c
ALL_POOLS=(media_a media_b media_c media_d)
CAP=85
D_CAP=75
declare -A SHOW_HOME=( ["Anime"]=media_c ["TV Shows"]=media_d ["K-Dramas"]=media_d )
LOG=/mnt/user/rdtdownloads/consolidate.log
RADARR_URL=http://localhost:7878
RADARR_CFG=/mnt/user/appdata/binhex-radarr/config.xml
VIDEO='.*\.(mkv|mp4|avi|m4v)$'

DRY_RUN=${DRY_RUN:-1}; REFRESH=0
for a in "$@"; do case "$a" in --run) DRY_RUN=0 ;; --refresh) REFRESH=1 ;; esac; done
command -v jq >/dev/null || { echo "jq not found"; exit 1; }

declare -A USED SIZE
for p in "${ALL_POOLS[@]}"; do
  read -r used avail < <(zfs list -Hp -o used,avail "$p")   # whole pool, incl. child datasets
  SIZE[$p]=$(( used + avail )); USED[$p]=$used
done
cap_of() { [[ "$1" == media_d ]] && echo "$D_CAP" || echo "$CAP"; }
fits() { (( (USED[$1] + $2) * 100 <= SIZE[$1] * $(cap_of "$1") )); }
log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
moved=0; fails=0

move_dir() { # from to rel bytes
  local from=$1 to=$2 rel=$3 bytes=$4
  log "MOVE $from -> $to  $(numfmt --to=iec "$bytes")  $rel"
  USED[$to]=$(( USED[$to] + bytes )); USED[$from]=$(( USED[$from] - bytes ))
  moved=$(( moved + bytes ))
  [[ "$DRY_RUN" == 0 ]] || return 0
  mkdir -p "/mnt/$to/Media/$rel"
  if rsync -a --remove-source-files "/mnt/$from/Media/$rel/" "/mnt/$to/Media/$rel/"; then
    find "/mnt/$from/Media/$rel" -depth -type d -empty -delete
  else
    log "RSYNC FAILED $rel"; fails=$(( fails + 1 ))
  fi
}

log "=== start v1.6 (DRY_RUN=$DRY_RUN, cap ${CAP}%, media_d cap ${D_CAP}%) ==="
for p in "${ALL_POOLS[@]}"; do log "$p before: $(( USED[$p] * 100 / SIZE[$p] ))%"; done

# ---------- Radarr: collections ----------
KEY=$(grep -oP '(?<=<ApiKey>)[^<]+' "$RADARR_CFG")
curl -fsS -o /dev/null -H "X-Api-Key: $KEY" "$RADARR_URL/api/v3/system/status" ||
  { log "ERROR: Radarr API not reachable at $RADARR_URL (is Radarr running?). Stopping."; exit 1; }
radarr_cmd() {
  local id st i
  id=$(curl -fsS -X POST -H "X-Api-Key: $KEY" -H 'Content-Type: application/json' \
        -d "{\"name\":\"$1\"}" "$RADARR_URL/api/v3/command" | jq -r .id)
  log "Radarr $1 started (id $id)"
  for i in $(seq 360); do
    st=$(curl -fsS -H "X-Api-Key: $KEY" "$RADARR_URL/api/v3/command/$id" | jq -r .status)
    [[ "$st" == completed || "$st" == failed || "$st" == aborted ]] && break
    sleep 5
  done
  log "Radarr $1: $st"
}
[[ "$REFRESH" == 1 ]] && { radarr_cmd RefreshCollections; radarr_cmd RefreshMovie; }

declare -A COLL CTITLE   # rel -> collection id, id -> title
while IFS=$'\t' read -r cid ctitle path; do
  CTITLE[$cid]=$ctitle
  if [[ "$path" =~ ^/movies/(.*)$ ]]; then rel="Movies/${BASH_REMATCH[1]}"
  elif [[ "$path" =~ ^/media_[abcd]/Media/(.*)$ ]]; then rel="${BASH_REMATCH[1]}"
  else continue; fi
  COLL[$rel]=$cid
done < <(curl -fsS -H "X-Api-Key: $KEY" "$RADARR_URL/api/v3/movie" |
         jq -r '.[] | select(.hasFile and (.collection.tmdbId // 0) != 0) | [.collection.tmdbId, .collection.title, .path] | @tsv')

# ---------- Movies: build units ----------
TMP=$(mktemp)
for p in "${ALL_POOLS[@]}"; do
  [[ -d "/mnt/$p/Media/Movies" ]] || continue
  ( cd "/mnt/$p/Media" &&
    find Movies -type f -regextype posix-extended -iregex "$VIDEO" -printf '%h\n' | sort -u |
    while IFS= read -r rel; do printf '%s\t%s\t%s\n' "$rel" "$p" "$(du -sb "$rel" | cut -f1)"; done )
done > "$TMP.raw"
# collections with 2+ movies on disk become one unit
declare -A CCOUNT
while IFS=$'\t' read -r rel p b; do c=${COLL[$rel]}; [[ -n "$c" ]] && CCOUNT[$c]=$(( ${CCOUNT[$c]:-0} + 1 )); done < "$TMP.raw"
while IFS=$'\t' read -r rel p b; do
  c=${COLL[$rel]}
  if [[ -n "$c" && ${CCOUNT[$c]} -ge 2 ]]; then u="C$c"; else u="M$rel"; fi
  printf '%s\t%s\t%s\t%s\n' "$u" "$p" "$b" "$rel"
done < "$TMP.raw" > "$TMP"
log "Movie units: $(cut -f1 "$TMP" | sort -u | wc -l) ($(grep -c '^C' "$TMP") movies in $(grep '^C' "$TMP" | cut -f1 | sort -u | wc -l) collections)"

# per unit: total bytes and bytes on each pool
declare -A UTOT UON
while IFS=$'\t' read -r u p b rel; do
  UTOT[$u]=$(( ${UTOT[$u]:-0} + b )); UON[$u|$p]=$(( ${UON[$u|$p]:-0} + b ))
done < "$TMP"
declare -A TARGET
whole_on() { [[ "${UON[$1|$2]:-0}" == "${UTOT[$1]}" ]]; }
# units sorted largest first, for pulling
mapfile -t UNITS < <(for u in "${!UTOT[@]}"; do echo "${UTOT[$u]}"$'\t'"$u"; done | sort -rn | cut -f2)

for p in "${FILL_ORDER[@]}"; do
  for u in "${UNITS[@]}"; do [[ -z "${TARGET[$u]}" ]] && whole_on "$u" "$p" && TARGET[$u]=$p; done
  for src in media_d "$OVERFLOW"; do
    for u in "${UNITS[@]}"; do
      [[ -n "${TARGET[$u]}" ]] && continue
      # pull units that sit (wholly or partly) on src and nowhere in a fill pool already handled
      (( ${UON[$u|$src]:-0} > 0 )) || continue
      need=$(( UTOT[$u] - ${UON[$u|$p]:-0} ))
      if fits "$p" "$need"; then
        TARGET[$u]=$p
        for q in "${ALL_POOLS[@]}"; do [[ "$q" != "$p" ]] && USED[$q]=$(( USED[$q] - ${UON[$u|$q]:-0} )); done
        USED[$p]=$(( USED[$p] + need ))
      fi
    done
  done
done
# leftovers: whole on overflow -> stay; anything on media_d -> overflow if room, else stay
for u in "${UNITS[@]}"; do
  [[ -n "${TARGET[$u]}" ]] && continue
  if whole_on "$u" "$OVERFLOW"; then TARGET[$u]=$OVERFLOW; continue; fi
  if (( ${UON[$u|media_d]:-0} == 0 && ${UON[$u|$OVERFLOW]:-0} == 0 )); then
    # split across media_a/media_b: join on the pool holding more of it, else the other one
    name=$u; [[ "$u" == C* ]] && name="${CTITLE[${u#C}]:-$u}"
    if (( ${UON[$u|media_a]:-0} >= ${UON[$u|media_b]:-0} )); then order=(media_a media_b); else order=(media_b media_a); fi
    TARGET[$u]=KEEP
    for p in "${order[@]}"; do
      need=$(( UTOT[$u] - ${UON[$u|$p]:-0} ))
      if fits "$p" "$need"; then
        TARGET[$u]=$p
        for q in "${ALL_POOLS[@]}"; do [[ "$q" != "$p" ]] && USED[$q]=$(( USED[$q] - ${UON[$u|$q]:-0} )); done
        USED[$p]=$(( USED[$p] + need )); log "JOIN split collection on $p  $name"; break
      fi
    done
    [[ "${TARGET[$u]}" == KEEP ]] && log "SPLIT across media_a/media_b, no room to join  $name"
    continue
  fi
  need=$(( UTOT[$u] - ${UON[$u|$OVERFLOW]:-0} ))
  if fits "$OVERFLOW" "$need"; then
    TARGET[$u]=$OVERFLOW
    for q in "${ALL_POOLS[@]}"; do [[ "$q" != "$OVERFLOW" ]] && USED[$q]=$(( USED[$q] - ${UON[$u|$q]:-0} )); done
    USED[$OVERFLOW]=$(( USED[$OVERFLOW] + need ))
  else
    TARGET[$u]=KEEP; name=$u; [[ "$u" == C* ]] && name="${CTITLE[${u#C}]:-$u}"; log "NO ROOM (stays put)  $(numfmt --to=iec "${UTOT[$u]}")  $name"
  fi
done

# the USED changes above were the plan; reset to real numbers and let move_dir track them
for p in "${ALL_POOLS[@]}"; do read -r used avail < <(zfs list -Hp -o used,avail "$p"); USED[$p]=$used; done
while IFS=$'\t' read -r u p b rel; do
  t=${TARGET[$u]}
  [[ "$t" == KEEP || "$t" == "$p" ]] && continue
  move_dir "$p" "$t" "$rel" "$b"
done < <(sort -t$'\t' -k1,1 -k4,4 "$TMP")
rm -f "$TMP" "$TMP.raw"

# ---------- Shows ----------
for t in "${!SHOW_HOME[@]}"; do
  home=${SHOW_HOME[$t]}
  for p in "${ALL_POOLS[@]}"; do
    [[ "$p" == "$home" && -d "/mnt/$p/Media/$t" ]] && continue
    [[ -d "/mnt/$p/Media/$t" ]] || continue
    while IFS= read -r -d '' show; do
      rel="$t/${show##*/}"; bytes=$(du -sb "$show" | cut -f1)
      if fits "$home" "$bytes"; then move_dir "$p" "$home" "$rel" "$bytes"
      else log "SHOW STAYS (no room on $home)  $(numfmt --to=iec "$bytes")  $p  $rel"; fi
    done < <(find "/mnt/$p/Media/$t" -mindepth 1 -maxdepth 1 -type d -print0)
  done
done

log "Total to move: $(numfmt --to=iec "$moved")   rsync failures: $fails"
for p in "${ALL_POOLS[@]}"; do log "$p after: $(( USED[$p] * 100 / SIZE[$p] ))%"; done
log "=== end ==="
