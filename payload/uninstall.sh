#!/usr/bin/env bash
set -euo pipefail

T3_PREFIX="${T3_PREFIX:-$HOME/.local/share/t3code}"
T3_BIN_DIR="${T3_BIN_DIR:-$HOME/.local/bin}"
T3_APP_DIR="${T3_APP_DIR:-$HOME/.local/share/applications}"
T3_ICON_DIR="${T3_ICON_DIR:-$HOME/.local/share/icons/hicolor/scalable/apps}"
T3_STATE_DIR="${T3_STATE_DIR:-$HOME/.local/state/t3code}"

rm -f "$T3_BIN_DIR/t3" "$T3_BIN_DIR/t3-desktop"
rm -f "$T3_APP_DIR/t3-code.desktop" "$T3_ICON_DIR/t3-code.svg"
rm -rf "$T3_PREFIX" "$T3_STATE_DIR"

if [[ "${1:-}" == "--purge" ]]; then
  rm -rf "$HOME/.t3"
  echo "==> Removed T3 Code and purged ~/.t3."
else
  echo "==> Removed T3 Code (kept ~/.t3/userdata; pass --purge to delete it)."
fi

if [[ -e /etc/sv/t3code || -L /var/service/t3code ]]; then
  echo "To remove the Void runit service, run:"
  echo "  doas rm -f /var/service/t3code && doas rm -rf /etc/sv/t3code"
fi
