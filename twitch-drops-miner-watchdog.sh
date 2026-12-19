#!/bin/bash
#description=v1.0, Every 15 min: restarts twitch-drops-miner if unhealthy or crashed, sends an Unraid notification
#name=twitch-drops-miner-watchdog
#
# twitch-drops-miner watchdog (obsidian), v1.0, 19 Dec 2026
# Schedule in User Scripts: Custom -> */15 * * * *
#
# Cost per run: one `docker inspect` (a few ms). No loops, no sleeps unless it restarts.
#
# What it does:
#   - running + healthy / starting      -> nothing (silent)
#   - running + unhealthy               -> docker restart + notification
#   - exited after a crash or OOM kill  -> docker start + notification
#   - stopped by you (Unraid stop/exit 0/143) -> left alone, silent
#   - no container / no healthcheck     -> one warning notification, then silent
#   - 3 failed restarts in a row        -> stops trying, sends an alert, resumes once it's healthy again

CONTAINER="twitch-drops-miner"
MAX_RESTARTS=3                       # give up after this many restarts in a row
STATE_DIR="/tmp/tdm-watchdog"        # RAM; resets on reboot, which is fine
NOTIFY="/usr/local/emhttp/webGui/scripts/notify"

mkdir -p "$STATE_DIR"
COUNT_FILE="$STATE_DIR/restarts"
WARNED_FILE="$STATE_DIR/warned"

notify() { # $1=level(normal|warning|alert) $2=subject $3=description
  "$NOTIFY" -e "TDM watchdog" -i "$1" -s "$2" -d "$3" >/dev/null 2>&1
  echo "[$1] $2: $3"
}

warn_once() { # avoid repeating the same setup warning every 15 min
  [ "$(cat "$WARNED_FILE" 2>/dev/null)" = "$1" ] && exit 0
  echo "$1" > "$WARNED_FILE"
  notify warning "$CONTAINER watchdog" "$2"
  exit 0
}

# Docker service off (e.g. array stopped) -> nothing to do
docker info >/dev/null 2>&1 || exit 0

# One inspect call gets everything we need
INFO=$(docker inspect -f '{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}|{{.State.ExitCode}}|{{.State.OOMKilled}}' "$CONTAINER" 2>/dev/null) \
  || warn_once "missing" "Container '$CONTAINER' not found. Watchdog is idle until it exists."
IFS='|' read -r STATUS HEALTH EXIT OOM <<< "$INFO"

[ "$HEALTH" = "none" ] && warn_once "nohealth" "'$CONTAINER' has no Docker healthcheck, so unhealthy can't be detected. Crash restarts still work."
rm -f "$WARNED_FILE"

COUNT=$(cat "$COUNT_FILE" 2>/dev/null || echo 0)

# Decide what's wrong, if anything
ACTION=""
if [ "$STATUS" = "running" ] && [ "$HEALTH" = "unhealthy" ]; then
  ACTION="restart"; REASON="was unhealthy"
elif [ "$STATUS" = "exited" ] || [ "$STATUS" = "dead" ]; then
  # 0 = clean exit, 143 = SIGTERM (Unraid/docker stop), 137 without OOM = stop timeout -> treat as intentional
  if [ "$OOM" = "true" ]; then
    ACTION="start"; REASON="was killed for running out of memory"
  elif [ "$EXIT" != "0" ] && [ "$EXIT" != "143" ] && [ "$EXIT" != "137" ]; then
    ACTION="start"; REASON="crashed (exit code $EXIT)"
  fi
fi

# Healthy / starting / stopped on purpose: reset counter and leave
if [ -z "$ACTION" ]; then
  if [ "$COUNT" -ge "$MAX_RESTARTS" ] && [ "$HEALTH" = "healthy" ]; then
    notify normal "$CONTAINER recovered" "Healthy again. Watchdog re-armed."
  fi
  [ "$HEALTH" = "healthy" ] && echo 0 > "$COUNT_FILE"
  exit 0
fi

# Restart-loop guard
if [ "$COUNT" -ge "$MAX_RESTARTS" ]; then
  if [ "$COUNT" -eq "$MAX_RESTARTS" ]; then
    notify alert "$CONTAINER needs a look" "Still broken after $MAX_RESTARTS restarts ($REASON). Watchdog has stopped restarting it. Check the logs."
    echo $((COUNT + 1)) > "$COUNT_FILE"
  fi
  exit 0
fi

echo $((COUNT + 1)) > "$COUNT_FILE"
if docker "$ACTION" "$CONTAINER" >/dev/null 2>&1; then
  notify warning "$CONTAINER restarted" "It $REASON, so the watchdog ran docker $ACTION (attempt $((COUNT + 1))/$MAX_RESTARTS)."
else
  notify alert "$CONTAINER restart failed" "It $REASON and docker $ACTION failed. Check Docker on obsidian."
fi
