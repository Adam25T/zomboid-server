#!/bin/bash
set -euo pipefail

# ----------------------
# Config (override via .env or environment)
# ----------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [[ -f .env ]]; then
    set -a
    # shellcheck disable=SC1091
    source .env
    set +a
fi

CONTAINER_NAME="zomboid"
DATA_DIR="${PZ_DATA_DIR:-/docker-volumes/project-zomboid/data}"
PUID="${PUID:-1000}"
PGID="${PGID:-1000}"

WIPE_WORLD=false
PULL_IMAGE=false
for arg in "$@"; do
    case "$arg" in
        --wipe-world)
            WIPE_WORLD=true
            ;;
        --pull)
            PULL_IMAGE=true
            ;;
        *)
            echo "Unknown option: $arg"
            echo "Usage: ./rebuild.sh [--wipe-world] [--pull]"
            exit 1
            ;;
    esac
done

: "${DATA_DIR:?DATA_DIR must not be empty}"
if [[ "$DATA_DIR" == "/" ]]; then
    echo "Refusing to wipe root directory '/'"
    exit 1
fi

run_maybe_sudo() {
    if [[ "$(id -u)" -eq 0 ]]; then
        "$@"
    elif [[ -d "$DATA_DIR" && -w "$DATA_DIR" && "$(stat -c %u "$DATA_DIR")" -eq "$(id -u)" ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

# ----------------------
# Stop container
# ----------------------
echo "Stopping container..."
docker compose down

# ----------------------
# Wipe data
# ----------------------
if [[ "$WIPE_WORLD" == true ]]; then
    echo "Wiping world saves only (preserving configs and server files)..."
    for dir in \
        "$DATA_DIR/Zomboid/Saves/Multiplayer" \
        "$DATA_DIR/Zomboid/Saves/Survival"; do
        if [[ -d "$dir" ]]; then
            run_maybe_sudo find "$dir" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
        fi
    done
else
    echo "Deleting all server data in $DATA_DIR..."
    if [[ -d "$DATA_DIR" ]]; then
        run_maybe_sudo find "$DATA_DIR" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
    fi
fi

# ----------------------
# Ensure directory and ownership
# ----------------------
echo "Ensuring ownership ($PUID:$PGID) and permissions..."
run_maybe_sudo mkdir -p "$DATA_DIR"
run_maybe_sudo chown -R "$PUID:$PGID" "$DATA_DIR"
run_maybe_sudo chmod -R u+rwX "$DATA_DIR"

# ----------------------
# Pull image (on full wipe or --pull) and start
# ----------------------
if [[ "$PULL_IMAGE" == true || "$WIPE_WORLD" == false ]]; then
    echo "Pulling latest LinuxGSM Project Zomboid image..."
    docker compose pull
fi

echo "Starting container..."
docker compose up -d

# ----------------------
# Status output
# ----------------------
echo ""
echo "Container started. On a fresh wipe, SteamCMD takes several minutes to download Project Zomboid."
echo ""
echo "Data directory:  $DATA_DIR"
echo "Server config:   $DATA_DIR/Zomboid/Server/pzserver.ini"
echo "Sandbox config:  $DATA_DIR/Zomboid/Server/pzserver_SandboxVars.lua"
echo "LinuxGSM config: $DATA_DIR/config-lgsm/pzserver/pzserver.cfg"
echo ""
echo "Useful commands:"
echo "  docker logs -f $CONTAINER_NAME"
echo "  docker exec -it --user linuxgsm $CONTAINER_NAME ./pzserver details"
echo "  docker exec -it --user linuxgsm $CONTAINER_NAME ./pzserver console"
echo "  docker exec -it --user linuxgsm $CONTAINER_NAME ./pzserver update"
echo "  docker exec -it --user linuxgsm $CONTAINER_NAME ./pzserver restart"
echo ""
echo "Use ./rebuild.sh --wipe-world to wipe only world saves (keeps configs and server files)."
echo "Use ./rebuild.sh --pull to force pulling the latest Docker image."
