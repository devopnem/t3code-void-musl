#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_USER="${SUDO_USER:-${DOAS_USER:-$USER}}"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
T3_PORT="${T3_PORT:-3773}"

[[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]] || {
  echo "[error] Could not resolve home directory for user '$TARGET_USER'." >&2
  exit 1
}

[[ -x "$TARGET_HOME/.local/bin/t3" ]] || {
  echo "[error] $TARGET_HOME/.local/bin/t3 not found. Run ./install.sh first." >&2
  exit 1
}

ELEVATE=""
if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  if command -v doas >/dev/null 2>&1; then
    ELEVATE="doas"
  elif command -v sudo >/dev/null 2>&1; then
    ELEVATE="sudo"
  else
    echo "[error] Root privileges (doas or sudo) required to install /etc/sv/t3code." >&2
    exit 1
  fi
fi

mkdir -p "$TARGET_HOME/.local/state/t3code/log"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

sed \
  -e "s|@TARGET_USER@|$TARGET_USER|g" \
  -e "s|@TARGET_HOME@|$TARGET_HOME|g" \
  -e "s|@T3_PORT@|$T3_PORT|g" \
  "$SCRIPT_DIR/t3code/run" > "$TMP_DIR/run"

sed \
  -e "s|@TARGET_USER@|$TARGET_USER|g" \
  -e "s|@TARGET_HOME@|$TARGET_HOME|g" \
  -e "s|@T3_PORT@|$T3_PORT|g" \
  "$SCRIPT_DIR/t3code/log/run" > "$TMP_DIR/log_run"

echo "==> Installing Void runit service /etc/sv/t3code for user '$TARGET_USER' (port $T3_PORT)..."
$ELEVATE mkdir -p /etc/sv/t3code/log
$ELEVATE install -m 0755 "$TMP_DIR/run" /etc/sv/t3code/run
$ELEVATE install -m 0755 "$TMP_DIR/log_run" /etc/sv/t3code/log/run
$ELEVATE ln -sfn /etc/sv/t3code /var/service/t3code

echo "==> Enabled /var/service/t3code."
echo "Check status:  ${ELEVATE:-} sv status t3code"
echo "View logs:     tail -f $TARGET_HOME/.local/state/t3code/log/current"
