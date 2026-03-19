#!/bin/bash
#
# Launch Claude Code in a hardened Docker container.
#
# Auth: Uses your host's `claude login` session.
# Usage:
#   ./run.sh /path/to/project          No database
#   ./run.sh --db /path/to/project     With PostgreSQL 16
#

CLAUDE_DIR="$HOME/.claude"
NETWORK_NAME="claude-sandbox-net"
POSTGRES_CONTAINER="claude-sandbox-postgres"
USE_DB=false

# Parse --db flag
POSITIONAL=()
for arg in "$@"; do
    case "$arg" in
        --db) USE_DB=true ;;
        *) POSITIONAL+=("$arg") ;;
    esac
done
set -- "${POSITIONAL[@]+"${POSITIONAL[@]}"}"

PROJECT_DIR="${1:?Usage: ./run.sh [--db] /path/to/project}"
PROJECT_DIR="$(cd "$PROJECT_DIR" 2>/dev/null && pwd)"

if [ ! -d "$PROJECT_DIR" ]; then
    echo "Error: $PROJECT_DIR is not a valid directory"
    exit 1
fi

# Check Claude login
if [ ! -f "$CLAUDE_DIR/.credentials.json" ]; then
    echo "Error: Claude Code is not logged in."
    echo "  Run: claude login"
    exit 1
fi

# Cleanup trap
cleanup() {
    if [ "$USE_DB" = true ]; then
        docker stop "$POSTGRES_CONTAINER" 2>/dev/null || true
        docker network rm "$NETWORK_NAME" 2>/dev/null || true
    fi
}
trap cleanup EXIT

# Optional mounts
OPTIONAL_MOUNTS=()
GITCONFIG_STATUS="not found, skipped"
if [ -f "$HOME/.gitconfig" ]; then
    OPTIONAL_MOUNTS+=(-v "$HOME/.gitconfig:/home/builder/.gitconfig:ro")
    GITCONFIG_STATUS="mounted (ro)"
fi
if [ -f "$CLAUDE_DIR/settings.json" ]; then
    OPTIONAL_MOUNTS+=(-v "$CLAUDE_DIR/settings.json:/home/builder/.claude/settings.json:ro")
fi

# Database setup
NETWORK_FLAGS=()
DB_ENV=()
DB_STATUS="none"
if [ "$USE_DB" = true ]; then
    docker stop "$POSTGRES_CONTAINER" 2>/dev/null || true
    docker rm "$POSTGRES_CONTAINER" 2>/dev/null || true
    docker network rm "$NETWORK_NAME" 2>/dev/null || true

    docker network create "$NETWORK_NAME" >/dev/null
    docker run -d --rm \
        --name "$POSTGRES_CONTAINER" \
        --network "$NETWORK_NAME" \
        -e POSTGRES_USER=sandbox \
        -e POSTGRES_PASSWORD=sandbox \
        -e POSTGRES_DB=sandbox \
        postgres:16-alpine >/dev/null

    echo -n "Waiting for PostgreSQL"
    retries=0
    while ! docker exec "$POSTGRES_CONTAINER" pg_isready -U sandbox -q 2>/dev/null; do
        echo -n "."
        sleep 1
        retries=$((retries + 1))
        if [ $retries -ge 30 ]; then
            echo " FAILED"
            exit 1
        fi
    done
    echo " ready"

    NETWORK_FLAGS=(--network "$NETWORK_NAME")
    DB_ENV=(
        -e "DATABASE_URL=postgresql+asyncpg://sandbox:sandbox@${POSTGRES_CONTAINER}:5432/sandbox"
        -e "DATABASE_URL_SYNC=postgresql://sandbox:sandbox@${POSTGRES_CONTAINER}:5432/sandbox"
        -e "POSTGRES_HOST=${POSTGRES_CONTAINER}"
        -e "POSTGRES_PORT=5432"
        -e "POSTGRES_USER=sandbox"
        -e "POSTGRES_PASSWORD=sandbox"
        -e "POSTGRES_DB=sandbox"
    )
    DB_STATUS="PostgreSQL 16 @ ${POSTGRES_CONTAINER}:5432"
fi

echo "==================================="
echo "Claude Code Sandbox (hardened)"
echo "==================================="
echo "Project:    $PROJECT_DIR"
echo "Auth:       Claude login session"
echo "Database:   $DB_STATUS"
echo "Filesystem: read-only root"
echo "Caps:       ALL dropped"
echo "Privesc:    blocked"
echo "gitconfig:  $GITCONFIG_STATUS"
echo "==================================="

docker run -it --rm \
    --name claude-sandbox \
    --hostname claude-sandbox \
    --init \
    --read-only \
    --cap-drop=ALL \
    --security-opt no-new-privileges \
    --memory=4g \
    --cpus=2 \
    --tmpfs /tmp \
    --tmpfs /run \
    --tmpfs /home/builder/.cache \
    --tmpfs /home/builder/.local \
    --tmpfs /home/builder/.npm-global \
    --tmpfs /home/builder/.config \
    "${NETWORK_FLAGS[@]}" \
    -v "$PROJECT_DIR:/home/builder/project" \
    -v "$CLAUDE_DIR/.credentials.json:/home/builder/.claude/.credentials.json:ro" \
    "${OPTIONAL_MOUNTS[@]}" \
    "${DB_ENV[@]}" \
    -e HOME="/home/builder" \
    -e npm_config_cache="/tmp/.npm" \
    -e PIP_CACHE_DIR="/tmp/.pip" \
    claude-sandbox
