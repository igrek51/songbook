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
: "${IMAGE:?set IMAGE}"
: "${ENV_FILE:?set ENV_FILE}"
: "${COMPOSE_FILE:?set COMPOSE_FILE}"

HOST="$DEPLOY_HOST"
REGISTRY="${IMAGE%%/*}"
RELEASE_VERSION="${RELEASE_VERSION:-$(sed -n 's/^RELEASE_VERSION *?= *//p' Makefile | head -1)}"
GIT_VERSION="${GIT_VERSION:-$(git describe --long --tags --dirty --always 2>/dev/null || true)}"

WITH_DATA=0
[ "${1:-}" = "--with-data" ] && WITH_DATA=1

[ -f "$ENV_FILE" ] || { echo "error: missing ENV_FILE=$ENV_FILE" >&2; exit 1; }
[ -f "$COMPOSE_FILE" ] || { echo "error: missing COMPOSE_FILE=$COMPOSE_FILE" >&2; exit 1; }

if [ "$WITH_DATA" = 1 ]; then
    : "${DB:?set DB when using --with-data}"
    [ -f "$DB" ] || { echo "error: missing DB=$DB" >&2; exit 1; }
fi

echo "==> checking ${HOST}"
if ! REMOTE_ARCH=$(ssh "$HOST" 'command -v docker >/dev/null && docker version --format "{{.Server.Arch}}"'); then
    echo "error: Docker Engine + Compose v2 must be installed and usable" >&2
    echo "       without sudo by the ${HOST} SSH user" >&2
    exit 1
fi

PLATFORM="${PLATFORM:-linux/${REMOTE_ARCH}}"
TARGET_ARCH="${PLATFORM#linux/}"
TARGET_ARCH="${TARGET_ARCH%%/*}"

echo "==> preparing ${HOST}:${REMOTE_DIR}"
ssh "$HOST" "sudo mkdir -p '$REMOTE_DIR/volumes/db' '$REMOTE_DIR/volumes/static/app' \
  && sudo chown -R \$(id -u):\$(id -g) '$REMOTE_DIR'"

echo "==> logging in to ${REGISTRY}"
docker login "$REGISTRY"

echo "==> building ${IMAGE} for ${PLATFORM} (release=${RELEASE_VERSION:-dev}, git=${GIT_VERSION:-dev})"
docker build --platform "$PLATFORM" \
    --build-arg GIT_VERSION="${GIT_VERSION:-dev}" \
    --build-arg RELEASE_VERSION="${RELEASE_VERSION:-dev}" \
    -t "$IMAGE" .

BUILT_ARCH="$(docker image inspect "$IMAGE" --format '{{.Architecture}}')"
if [[ "$BUILT_ARCH" != "$TARGET_ARCH" ]]; then
    echo "error: built image is ${BUILT_ARCH}, expected ${TARGET_ARCH}" >&2
    exit 1
fi

echo "==> pushing ${IMAGE}"
docker push "$IMAGE"

echo "==> copying compose and env"
rsync -avh --info=progress2 "$COMPOSE_FILE" "$HOST:$REMOTE_DIR/compose.yaml"
rsync -avh --info=progress2 "$ENV_FILE" "$HOST:$REMOTE_DIR/.env"
ssh "$HOST" "chmod 600 '$REMOTE_DIR/.env'"

if [ -d static/app ]; then
    echo "==> syncing PWA static/app to ${HOST}:${REMOTE_DIR}/volumes/static/app"
    rsync -az --delete --delay-updates --chmod=D755,F644 \
        static/app/ "$HOST:$REMOTE_DIR/volumes/static/app/"
fi

if [ "$WITH_DATA" = 1 ]; then
    echo "==> checking integrity of $DB"
    [ "$(sqlite3 "$DB" 'PRAGMA integrity_check;')" = ok ] || {
        echo "error: integrity check failed: $DB" >&2
        exit 1
    }
    echo "==> restoring crude.sqlite from backup"
    ssh "$HOST" "cd '$REMOTE_DIR' && SONGBOOK_IMAGE='$IMAGE' COMPOSE_DISABLE_ENV_FILE=1 docker compose stop songbook-api-v2" || true
    ssh "$HOST" "cd '$REMOTE_DIR' && if [ -f volumes/db/crude.sqlite ]; then cp volumes/db/crude.sqlite volumes/db/crude.sqlite.bak-\$(date +%Y%m%d%H%M%S); fi"
    rsync -avh --info=progress2 --no-owner --no-group --rsync-path="sudo rsync" \
        "$DB" "$HOST:$REMOTE_DIR/volumes/db/crude.sqlite"
fi

echo "==> data dir -> 1000:1000"
ssh "$HOST" "sudo chown -R 1000:1000 '$REMOTE_DIR/volumes/db'"

echo "==> pulling ${IMAGE} on ${HOST}"
if ! ssh "$HOST" "cd '$REMOTE_DIR' && SONGBOOK_IMAGE='$IMAGE' COMPOSE_DISABLE_ENV_FILE=1 docker compose pull songbook-api-v2"; then
    echo "error: pull failed; log in on ${HOST} with:" >&2
    echo "       ssh -t ${HOST} docker login ${REGISTRY}" >&2
    exit 1
fi

echo "==> recreating container"
ssh "$HOST" "cd '$REMOTE_DIR' && SONGBOOK_IMAGE='$IMAGE' COMPOSE_DISABLE_ENV_FILE=1 docker compose up -d --force-recreate --remove-orphans"

echo "==> container status"
ssh "$HOST" "cd '$REMOTE_DIR' && SONGBOOK_IMAGE='$IMAGE' COMPOSE_DISABLE_ENV_FILE=1 docker compose ps"

echo "==> done: ${HOST}:${REMOTE_DIR}"
