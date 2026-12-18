#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
T3_PREFIX="${T3_PREFIX:-$HOME/.local/share/t3code}"
T3_BIN_DIR="${T3_BIN_DIR:-$HOME/.local/bin}"
T3_APP_DIR="${T3_APP_DIR:-$HOME/.local/share/applications}"
T3_ICON_DIR="${T3_ICON_DIR:-$HOME/.local/share/icons/hicolor/scalable/apps}"
T3_STATE_DIR="${T3_STATE_DIR:-$HOME/.local/state/t3code}"

NO_DESKTOP=0
if [[ "${1:-}" == "--no-desktop" ]]; then
  NO_DESKTOP=1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "[error] System 'node' not found. Install it on Void Linux with:" >&2
  echo "  doas xbps-install -Su nodejs" >&2
  exit 1
fi

BUILT_ABI="$(cat "$SCRIPT_DIR/NODE_ABI" 2>/dev/null || true)"
LOCAL_ABI="$(node -p 'process.versions.modules' 2>/dev/null || true)"
if [[ -n "$BUILT_ABI" && -n "$LOCAL_ABI" && "$BUILT_ABI" != "$LOCAL_ABI" ]]; then
  BUILT_VER="$(cat "$SCRIPT_DIR/NODE_VERSION" 2>/dev/null || echo unknown)"
  echo "[warn] Node.js ABI mismatch: built with ${BUILT_VER} (ABI ${BUILT_ABI}), local is $(node --version) (ABI ${LOCAL_ABI})." >&2
  echo "[warn] If terminal PTY fails, update Void nodejs with: doas xbps-install -Su nodejs" >&2
fi

echo "==> Installing prebuilt T3 Code (Void x86_64-musl, system Node.js) into $T3_PREFIX..."
mkdir -p "$T3_BIN_DIR" "$T3_STATE_DIR"
rm -rf "$T3_PREFIX"
mkdir -p "$T3_PREFIX"

if [[ -d "$SCRIPT_DIR/runtime" ]]; then
  cp -a "$SCRIPT_DIR/runtime" "$T3_PREFIX/runtime"
fi
cp -a "$SCRIPT_DIR/app" "$T3_PREFIX/app"
cp -a "$SCRIPT_DIR/uninstall.sh" "$T3_PREFIX/uninstall.sh"
cp -a "$SCRIPT_DIR/runit" "$T3_PREFIX/runit"
cp -f "$SCRIPT_DIR/VERSION" "$T3_PREFIX/VERSION" 2>/dev/null || true
cp -f "$SCRIPT_DIR/NODE_VERSION" "$T3_PREFIX/NODE_VERSION" 2>/dev/null || true
cp -f "$SCRIPT_DIR/NODE_ABI" "$T3_PREFIX/NODE_ABI" 2>/dev/null || true
chmod 0755 "$T3_PREFIX/uninstall.sh"

install -m 0755 "$SCRIPT_DIR/bin/t3" "$T3_BIN_DIR/t3"
install -m 0755 "$SCRIPT_DIR/bin/t3-desktop" "$T3_BIN_DIR/t3-desktop"

if [[ "$NO_DESKTOP" -eq 0 ]]; then
  echo "==> Installing GNOME desktop launcher and icon..."
  mkdir -p "$T3_APP_DIR" "$T3_ICON_DIR"
  install -m 0644 "$SCRIPT_DIR/desktop/t3-code.svg" "$T3_ICON_DIR/t3-code.svg"
  sed "s|@T3_DESKTOP_BIN@|$T3_BIN_DIR/t3-desktop|g" "$SCRIPT_DIR/desktop/t3-code.desktop" > "$T3_APP_DIR/t3-code.desktop"
  chmod 0644 "$T3_APP_DIR/t3-code.desktop"
  command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$T3_APP_DIR" >/dev/null 2>&1 || true
  command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
fi

echo "==> Verifying installed binary..."
"$T3_BIN_DIR/t3" --version

cat <<EOF

Installation complete! (Zero local compilation required.)

Commands:
  t3               Start T3 Code server and open the web UI
  t3 serve         Start headless server (default port 3773)
  t3-desktop       Open T3 Code in a dedicated browser app window

Optional Void runit background service:
  $T3_PREFIX/runit/install-runit-service.sh
EOF

if [[ ":$PATH:" != *":$T3_BIN_DIR:"* ]]; then
  echo "[warn] $T3_BIN_DIR is not in your PATH. Add:"
  echo '  export PATH="$HOME/.local/bin:$PATH"'
fi
