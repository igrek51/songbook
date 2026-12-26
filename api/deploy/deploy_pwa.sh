#!/usr/bin/env bash
set -euo pipefail

if [ -n "${DEPLOY_CONFIG_FILE:-}" ]; then
    [ -f "$DEPLOY_CONFIG_FILE" ] || { echo "error: missing $DEPLOY_CONFIG_FILE" >&2; exit 1; }
    set -a
    # shellcheck source=/dev/null
    . "$DEPLOY_CONFIG_FILE"
    set +a
fi

cd "$(dirname "${BASH_SOURCE[0]}")/.."

: "${DEPLOY_HOST:?set DEPLOY_HOST (or pass DEPLOY_CONFIG_FILE)}"
: "${REMOTE_DIR:?set REMOTE_DIR}"

LOCAL_APP_DIR="static/app"

if [ ! -f "$LOCAL_APP_DIR/index.html" ]; then
    echo "error: missing $LOCAL_APP_DIR/index.html (run make fl-web-sync-api first)" >&2
    exit 1
fi

echo "==> syncing PWA bundle to ${DEPLOY_HOST}:${REMOTE_DIR}/volumes/static/app"
ssh "$DEPLOY_HOST" "mkdir -p '$REMOTE_DIR/volumes/static/app'"
rsync -azh --delete --delay-updates --chmod=D755,F644 --stats \
    "$LOCAL_APP_DIR/" "$DEPLOY_HOST:$REMOTE_DIR/volumes/static/app/"

echo "==> done: ${DEPLOY_HOST}:${REMOTE_DIR}/volumes/static/app"
