#!/bin/bash

set -Eeuo pipefail

readonly APP_USER="${YTARR_APP_USER:-ytarr}"
readonly APP_GROUP="${YTARR_APP_GROUP:-ytarr}"
readonly INSTALL_ROOT="${YTARR_INSTALL_ROOT:-/opt/ytarr}"
readonly STATE_ROOT="${YTARR_STATE_ROOT:-/var/lib/ytarr}"
readonly ENV_FILE="${YTARR_ENV_FILE:-/etc/ytarr/ytarr.env}"
readonly SERVICE_NAME="${YTARR_SERVICE_NAME:-ytarr}"

usage() {
  echo "Usage: $0 [--dry-run] TARGET_VERSION" >&2
}

dry_run="false"
if [[ "${1:-}" == "--dry-run" ]]; then
  dry_run="true"
  shift
fi

if [[ $# -ne 1 ]]; then
  usage
  exit 1
fi

readonly TARGET_VERSION="$1"
readonly TARGET_DIR="$INSTALL_ROOT/versions/$TARGET_VERSION"
readonly CURRENT_LINK="$INSTALL_ROOT/current"

if [[ "$EUID" -ne 0 && "$dry_run" != "true" ]]; then
  echo "rollback-release.sh must run as root" >&2
  exit 1
fi

if [[ ! -d "$TARGET_DIR" ]]; then
  echo "Release $TARGET_VERSION is not installed" >&2
  exit 1
fi

backup_dir="$(find "$STATE_ROOT/backups" -mindepth 1 -maxdepth 1 -type d \
  -name "from-${TARGET_VERSION}-to-*" -printf '%T@ %p\n' \
  | sort -rn \
  | head -n 1 \
  | cut -d' ' -f2-)"

if [[ -z "$backup_dir" || ! -f "$backup_dir/ytarr.db" ]]; then
  echo "No database backup is available for release $TARGET_VERSION" >&2
  exit 1
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a
: "${DATABASE_PATH:?DATABASE_PATH must be set in $ENV_FILE}"
PORT="${PORT:-4000}"

if [[ "$dry_run" == "true" ]]; then
  echo "Dry run: no changes will be made"
  echo "Would stop ${SERVICE_NAME}.service"
  echo "Would replace $DATABASE_PATH with $backup_dir/ytarr.db"

  for suffix in wal shm; do
    if [[ -f "$backup_dir/ytarr.db-$suffix" ]]; then
      echo "Would restore $backup_dir/ytarr.db-$suffix to ${DATABASE_PATH}-$suffix"
    else
      echo "Would remove ${DATABASE_PATH}-$suffix"
    fi
  done

  echo "Would atomically point $CURRENT_LINK to $TARGET_DIR"
  echo "Would start ${SERVICE_NAME}.service and check http://127.0.0.1:${PORT}/health/ready"
  exit 0
fi

systemctl stop "${SERVICE_NAME}.service"
rm -f "$DATABASE_PATH" "${DATABASE_PATH}-wal" "${DATABASE_PATH}-shm"
install -o "$APP_USER" -g "$APP_GROUP" -m 0640 "$backup_dir/ytarr.db" "$DATABASE_PATH"

for suffix in wal shm; do
  if [[ -f "$backup_dir/ytarr.db-$suffix" ]]; then
    install -o "$APP_USER" -g "$APP_GROUP" -m 0640 \
      "$backup_dir/ytarr.db-$suffix" "${DATABASE_PATH}-$suffix"
  fi
done

ln -sfn "$TARGET_DIR" "$CURRENT_LINK.rollback"
mv -Tf "$CURRENT_LINK.rollback" "$CURRENT_LINK"
systemctl start "${SERVICE_NAME}.service"

for _attempt in $(seq 1 30); do
  if curl --fail --silent --show-error "http://127.0.0.1:${PORT}/health/ready" >/dev/null; then
    echo "Rolled back Ytarr to $TARGET_VERSION"
    exit 0
  fi

  sleep 2
done

echo "Release $TARGET_VERSION did not become ready after rollback" >&2
exit 1