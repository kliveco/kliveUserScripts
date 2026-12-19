#!/bin/bash
# Heartbeats v1.1 (User Script on obsidian, custom schedule)
# Sends Uptime Kuma push heartbeats: UP if the container runs and its port answers, DOWN otherwise.
# Push URL and tokens come from the .env file (see .env.example), never from this file.

ENV_FILE="${ENV_FILE:-/boot/config/plugins/user.scripts/kliveUserScripts.env}"
[ -f "$ENV_FILE" ] && . "$ENV_FILE"
: "${KUMA_URL:?KUMA_URL not set, add it to $ENV_FILE}"

# Format: "DOCKER_CONTAINER_NAME|PUSH_TOKEN|PORT"
SERVICES=(
    "homebridge|${KUMA_TOKEN_HOMEBRIDGE}|8581"
    "rdt-client|${KUMA_TOKEN_RDTCLIENT}|6500"
    "syncthing|${KUMA_TOKEN_SYNCTHING}|8384"
)

# Function to ping a port and confirm it's responsive
check_port() {
    local host="localhost"
    local port=$1

    curl --connect-timeout 1 -s "http://${host}:${port}" > /dev/null
    return $?
}

# Iterate through services and handle Docker/container/port logic
for SERVICE in "${SERVICES[@]}"; do
    CONTAINER_NAME=$(echo "$SERVICE" | cut -d'|' -f1)
    TOKEN=$(echo "$SERVICE" | cut -d'|' -f2)
    PORT=$(echo "$SERVICE" | cut -d'|' -f3)
    if [ -z "$TOKEN" ]; then echo "[SKIP] No push token set for $CONTAINER_NAME"; continue; fi
    HEARTBEAT_URL_UP="${KUMA_URL%/}/api/push/${TOKEN}?status=up&msg=OK&ping="
    HEARTBEAT_URL_DOWN="${HEARTBEAT_URL_UP/status=up/status=down}"

    echo "----------------------------"
    echo "[CHECK] Checking docker container: $CONTAINER_NAME"

    if docker ps --filter "name=^/${CONTAINER_NAME}$" --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo "[OK] $CONTAINER_NAME is running. Checking port $PORT..."

        if check_port "$PORT"; then
            echo "[OK] Port $PORT is responsive."
            curl -s "$HEARTBEAT_URL_UP" > /dev/null && echo "[OK] Heartbeat UP sent." || echo "[ERROR] Failed to send UP heartbeat."
        else
            echo "[WARN] Port $PORT is NOT responsive. Service UP / Port DOWN - service is not exposed"
            curl -s "$HEARTBEAT_URL_DOWN" > /dev/null && echo "[OK] Heartbeat DOWN sent." || echo "[ERROR] Failed to send DOWN heartbeat."
        fi
    else
        echo "[ERROR] $CONTAINER_NAME is NOT running. Service DOWN"
        curl -s "$HEARTBEAT_URL_DOWN" > /dev/null && echo "[OK] Heartbeat DOWN sent." || echo "[ERROR] Failed to send DOWN heartbeat."
    fi
done

echo -e "----------------------------\n[OK] Script execution completed.\n"
