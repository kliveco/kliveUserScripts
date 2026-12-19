#!/bin/bash
#description=v1.0, Every 12h: restarts twitch-drops-miner so it can't get stuck at 100% CPU (skips if stopped)
# Schedule in User Scripts: Custom -> 30 5,17 * * *
# Restart twitch-drops-miner every 12h so it can't stay stuck at 100% CPU
C=twitch-drops-miner

if [ "$(docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null)" = "true" ]; then
  if docker restart "$C" >/dev/null; then
    echo "twitch-restart: $C restarted"
    logger -t twitch-restart "$C restarted"
  else
    echo "twitch-restart: FAILED to restart $C"
    logger -t twitch-restart "FAILED to restart $C"
  fi
else
  echo "twitch-restart: $C not running, skipped"
  logger -t twitch-restart "$C not running, skipped"
fi
