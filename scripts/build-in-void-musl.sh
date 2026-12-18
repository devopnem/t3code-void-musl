#!/bin/sh
set -eu

export PATH="/usr/libexec/chroot-git:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

echo "==> Updating xbps and installing minimal Void musl build tools..."
xbps-install -Suy -c /cache/xbps-cache xbps || true
PKGS="bash curl tar xz gzip python3 make gcc binutils musl-devel linux-headers pkg-config ca-certificates coreutils findutils"
if [ "${WITH_RESOURCE_MONITOR:-false}" = "true" ]; then
  PKGS="$PKGS rust cargo"
fi
# shellcheck disable=SC2086
xbps-install -Sy -c /cache/xbps-cache $PKGS

echo "==> Resolving standalone musl Node.js runtime from unofficial-builds.nodejs.org..."
NODE_INFO="$(python3 - <<'PY'
import json
import re
import urllib.request
from pathlib import Path

pkg = json.loads(Path("/src/package.json").read_text(encoding="utf-8"))
engine = pkg.get("engines", {}).get("node", "")
pm = pkg.get("packageManager", "pnpm@latest")

m = re.search(r"(\d+)\.(\d+)\.(\d+)", engine)
want_exact = f"v{m.group(1)}.{m.group(2)}.{m.group(3)}" if m else None
want_major = int(m.group(1)) if m else None

req = urllib.request.Request(
    "https://unofficial-builds.nodejs.org/download/release/index.json",
    headers={"User-Agent": "t3code-void-musl-builder/2.0"},
)
with urllib.request.urlopen(req, timeout=30) as resp:
    index = json.loads(resp.read().decode("utf-8"))

musl_entries = [e for e in index if "linux-x64-musl" in e.get("files", [])]
chosen = None
if want_exact:
    for e in musl_entries:
        if e["version"] == want_exact:
            chosen = e["version"]
            break
if not chosen and want_major:
    for e in musl_entries:
        if e["version"].startswith(f"v{want_major}."):
            chosen = e["version"]
            break
if not chosen:
    for e in musl_entries:
        if e.get("lts"):
            chosen = e["version"]
            break
if not chosen and musl_entries:
    chosen = musl_entries[0]["version"]

assert chosen, "No linux-x64-musl Node.js release found"

srv_pkg = json.loads(Path("/src/apps/server/package.json").read_text(encoding="utf-8"))
t3_ver = srv_pkg.get("version", "0.0.0")
pnpm_spec = pm if pm.startswith("pnpm@") else "pnpm@latest"
print(f"{chosen} {pnpm_spec} {t3_ver}")
PY
)"

NODE_VER="$(echo "$NODE_INFO" | awk '{print $1}')"
PNPM_SPEC="$(echo "$NODE_INFO" | awk '{print $2}')"
T3_VER="$(echo "$NODE_INFO" | awk '{print $3}')"

echo "==> Selected Node.js musl: $NODE_VER | Package manager: $PNPM_SPEC | T3 version: $T3_VER"

mkdir -p /opt/node-musl
NODE_TARBALL="node-${NODE_VER}-linux-x64-musl.tar.xz"
curl -fsSL "https://unofficial-builds.nodejs.org/download/release/${NODE_VER}/${NODE_TARBALL}" \
  | tar -xJ --strip-components=1 -C /opt/node-musl

export PATH="/opt/node-musl/bin:$PATH"
node --version
ldd /opt/node-musl/bin/node || true

echo "==> Installing $PNPM_SPEC..."
npm install -g "$PNPM_SPEC"
pnpm --version

cd /src
export npm_config_foreground_scripts=true
export PYTHON="/usr/bin/python3"
export CI=true

echo "==> Installing dependencies and compiling native node-pty for x86_64-musl..."
pnpm install --store-dir /cache/pnpm-store --config.manage-package-manager-versions=false

echo "==> Building T3 Code server and web client..."
# Current upstream has no `build` npm script in apps/server (`t3`): that name
# now exists only as a vite-plus task (apps/server/vite.config.ts ->
# scripts/cli.ts build). `pnpm --filter t3... build` therefore silently
# builds only dependencies that still have a `build` script (i.e. the web
# app, whose Rolldown direct-eval warning from speech-rule-engine is just a
# warning) and never produces apps/server/dist/bin.mjs. Build the web app,
# then the server bundle (`vp pack` via `build:bundle`), explicitly.
# The staging steps below copy apps/web/dist into dist/client, as upstream's
# cli.ts build does.
if node -e "process.exit(require('/src/apps/server/package.json').scripts['build:bundle'] ? 0 : 1)"; then
  pnpm --filter @t3tools/web build
  pnpm --filter t3 build:bundle
else
  # Older upstream refs: server still has a plain `build` script.
  pnpm --filter t3... build
  if [ ! -d /src/apps/web/dist ]; then
    pnpm --filter @t3tools/web... build || true
  fi
fi

if [ "${WITH_RESOURCE_MONITOR:-false}" = "true" ] && command -v cargo >/dev/null 2>&1; then
  echo "==> Building optional native/resource-monitor..."
  cargo build --locked --release --manifest-path /src/native/resource-monitor/Cargo.toml
fi

test -f /src/apps/server/dist/bin.mjs || {
  echo "[error] /src/apps/server/dist/bin.mjs was not produced" >&2
  ls -la /src/apps/server/dist 2>&1 >&2 || true
  ls -la /src/apps/web/dist 2>&1 >&2 || true
  exit 1
}

BUNDLE_NAME="t3code-void-musl-${T3_VER}-x86_64"
STAGE="/tmp/stage/${BUNDLE_NAME}"
rm -rf /tmp/stage
mkdir -p "${STAGE}/runtime/bin" "${STAGE}/app"

echo "==> Staging standalone musl bundle into ${STAGE}..."
cp -a /opt/node-musl/bin/node "${STAGE}/runtime/bin/node"
chmod 0755 "${STAGE}/runtime/bin/node"

# Deploy pruned production server package (includes compiled node-pty)
if pnpm --filter t3 --prod deploy --legacy "${STAGE}/app"; then
  echo "==> pnpm deploy succeeded."
else
  echo "==> pnpm deploy failed; falling back to direct server + node_modules copy..."
  cp -a /src/apps/server/package.json "${STAGE}/app/"
  cp -a /src/apps/server/node_modules "${STAGE}/app/node_modules" 2>/dev/null || true
fi

rm -rf "${STAGE}/app/dist"
cp -a /src/apps/server/dist "${STAGE}/app/dist"

if [ -d /src/apps/web/dist ] && [ ! -d "${STAGE}/app/dist/client" ]; then
  cp -a /src/apps/web/dist "${STAGE}/app/dist/client"
fi

if [ -f /src/native/resource-monitor/target/release/resource-monitor ]; then
  mkdir -p "${STAGE}/runtime/bin"
  cp -a /src/native/resource-monitor/target/release/resource-monitor "${STAGE}/runtime/bin/resource-monitor"
  chmod 0755 "${STAGE}/runtime/bin/resource-monitor"
fi

# Copy local installer, wrappers, GNOME desktop entry, and Void runit service files
cp -a /work/payload/. "${STAGE}/"
chmod 0755 "${STAGE}/install.sh" "${STAGE}/uninstall.sh" \
  "${STAGE}/bin/t3" "${STAGE}/bin/t3-desktop" \
  "${STAGE}/runit/install-runit-service.sh" \
  "${STAGE}/runit/t3code/run" "${STAGE}/runit/t3code/log/run"

printf '%s\n' "$T3_VER" > "${STAGE}/VERSION"
printf '%s\n' "$NODE_VER" > "${STAGE}/NODE_VERSION"

echo "==> Running isolated Void musl smoke test..."
SMOKE_OUT="$(NODE_PATH="" "${STAGE}/runtime/bin/node" --no-global-search-paths "${STAGE}/app/dist/bin.mjs" --version 2>&1)"
echo "Smoke test output: $SMOKE_OUT"

TARBALL="${BUNDLE_NAME}.tar.gz"
echo "==> Packaging /out/${TARBALL}..."
tar -czf "/out/${TARBALL}" -C /tmp/stage "${BUNDLE_NAME}"
(cd /out && sha256sum "${TARBALL}" > SHA256SUMS.txt)

cat > /out/metadata.env <<EOF
version=${T3_VER}
node_version=${NODE_VER}
bundle_name=${BUNDLE_NAME}
tarball=${TARBALL}
EOF

ls -lh "/out/${TARBALL}"
