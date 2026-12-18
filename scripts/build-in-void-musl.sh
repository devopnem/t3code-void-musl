#!/bin/sh
set -eu

export PATH="/usr/libexec/chroot-git:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

echo "==> Updating xbps and installing Void musl build tools + system nodejs..."
xbps-install -Suy -c /cache/xbps-cache xbps || true
PKGS="bash curl tar xz gzip python3 make gcc binutils musl-devel linux-headers pkg-config ca-certificates coreutils findutils nodejs"
if [ "${WITH_RESOURCE_MONITOR:-false}" = "true" ]; then
  PKGS="$PKGS rust cargo"
fi
# shellcheck disable=SC2086
xbps-install -Sy -c /cache/xbps-cache $PKGS

NODE_VER="$(node --version)"
NODE_ABI="$(node -p 'process.versions.modules')"
echo "==> Using Void Linux system Node.js: ${NODE_VER} (ABI ${NODE_ABI})"

META_INFO="$(python3 - <<'PY'
import json
from pathlib import Path

pkg = json.loads(Path("/src/package.json").read_text(encoding="utf-8"))
pm = pkg.get("packageManager", "pnpm@latest")
srv_pkg = json.loads(Path("/src/apps/server/package.json").read_text(encoding="utf-8"))
t3_ver = srv_pkg.get("version", "0.0.0")
pnpm_spec = pm if pm.startswith("pnpm@") else "pnpm@latest"
print(f"{pnpm_spec} {t3_ver}")
PY
)"

PNPM_SPEC="$(echo "$META_INFO" | awk '{print $1}')"
T3_VER="$(echo "$META_INFO" | awk '{print $2}')"
echo "==> Package manager: ${PNPM_SPEC} | T3 Code version: ${T3_VER}"

echo "==> Installing ${PNPM_SPEC}..."
npm install -g "$PNPM_SPEC"
pnpm --version

cd /src
export npm_config_foreground_scripts=true
export PYTHON="/usr/bin/python3"
export CI=true

echo "==> Installing dependencies and compiling native node-pty against Void system Node.js..."
pnpm install \
  --store-dir /cache/pnpm-store \
  --config.manage-package-manager-versions=false \
  --config.engine-strict=false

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
mkdir -p "${STAGE}/app"

echo "==> Staging Void x86_64-musl bundle into ${STAGE} (system Node.js, no bundled node)..."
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

echo "==> Pruning non-Void-x86_64-musl files, source maps, build objects, and bloat..."
BEFORE_SIZE="$(du -sh "${STAGE}/app" | awk '{print $1}')"

# 1. Remove source maps everywhere (dist + node_modules)
find "${STAGE}/app" -type f \( -name '*.map' -o -name '*.tsbuildinfo' \) -delete

# 2. Remove non-Linux / non-x64 / glibc-only platform directories and binaries inside node_modules
if [ -d "${STAGE}/app/node_modules" ]; then
  # Remove directories for Windows, macOS, BSD, Android, iOS, ARM, 32-bit, other arches, and glibc-only Linux
  find "${STAGE}/app/node_modules" -depth -type d \( \
    -iname '*win32*' -o -iname '*windows*' -o -iname '*darwin*' -o -iname '*macos*' \
    -o -iname '*freebsd*' -o -iname '*openbsd*' -o -iname '*netbsd*' -o -iname '*sunos*' \
    -o -iname '*android*' -o -iname '*ios*' -o -iname '*cygwin*' \
    -o -iname '*arm64*' -o -iname '*armv7*' -o -iname '*armhf*' -o -iname '*linux-arm*' \
    -o -iname '*ia32*' -o -iname '*ppc64*' -o -iname '*s390x*' -o -iname '*riscv64*' \
    -o -iname '*loong64*' -o -iname '*mips*' \
    -o -iname '*linux-x64-gnu*' -o -iname '*linux-x64-glibc*' \
  \) -exec rm -rf {} +

  # Remove Windows/macOS executables, libraries, and native build intermediates
  find "${STAGE}/app/node_modules" -type f \( \
    -iname '*.exe' -o -iname '*.dll' -o -iname '*.pdb' -o -iname '*.lib' -o -iname '*.exp' \
    -o -iname '*.dylib' -o -iname '*.bat' -o -iname '*.cmd' -o -iname '*.ps1' \
    -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' \
    -o -name '*.c' -o -name '*.cc' -o -name '*.cpp' -o -name '*.h' -o -name '*.hpp' \
    -o -name '*.o' -o -name '*.a' -o -name '*.gyp' -o -name '*.gypi' \
    -o -name '*.md' -o -name '*.markdown' -o -name '*.rst' \
    -o -name 'Makefile' -o -name '*.mk' -o -name '*.bak' \
  \) -delete

  # Remove intermediate node-gyp object trees, tests, docs, and examples
  find "${STAGE}/app/node_modules" -depth -type d \( \
    -name 'obj.target' -o -name '.deps' \
    -o -name 'test' -o -name 'tests' -o -name '__tests__' \
    -o -name 'docs' -o -name 'doc' -o -name 'example' -o -name 'examples' \
    -o -name '.github' -o -name 'benchmark' -o -name 'benchmarks' \
  \) -exec rm -rf {} +

  # Remove broken symlinks left behind after pruning
  find "${STAGE}/app/node_modules" -xtype l -delete 2>/dev/null || true

  # Remove empty directories
  find "${STAGE}/app/node_modules" -depth -type d -empty -delete 2>/dev/null || true
fi

# 3. Strip ELF debug symbols from compiled native binaries (.node / resource-monitor)
find "${STAGE}" -type f \( -name '*.node' -o -name 'resource-monitor' \) \
  -exec strip --strip-unneeded {} + 2>/dev/null || true

AFTER_SIZE="$(du -sh "${STAGE}/app" | awk '{print $1}')"
echo "==> Stage size: ${BEFORE_SIZE} -> ${AFTER_SIZE}"
echo "==> Top 15 largest items remaining in staged app:"
du -sh "${STAGE}/app"/* "${STAGE}/app/node_modules"/* "${STAGE}/app/node_modules"/.pnpm/* 2>/dev/null \
  | sort -hr | head -n 15 || true

# Copy local installer, wrappers, GNOME desktop entry, and Void runit service files
cp -a /work/payload/. "${STAGE}/"
chmod 0755 "${STAGE}/install.sh" "${STAGE}/uninstall.sh" \
  "${STAGE}/bin/t3" "${STAGE}/bin/t3-desktop" \
  "${STAGE}/runit/install-runit-service.sh" \
  "${STAGE}/runit/t3code/run" "${STAGE}/runit/t3code/log/run"

printf '%s\n' "$T3_VER" > "${STAGE}/VERSION"
printf '%s\n' "$NODE_VER" > "${STAGE}/NODE_VERSION"
printf '%s\n' "$NODE_ABI" > "${STAGE}/NODE_ABI"

echo "==> Running isolated Void musl smoke test with system Node.js..."
SMOKE_OUT="$(NODE_PATH="" node --no-global-search-paths "${STAGE}/app/dist/bin.mjs" --version 2>&1)"
echo "Smoke test output: $SMOKE_OUT"

TARBALL="${BUNDLE_NAME}.tar.xz"
echo "==> Packaging /out/${TARBALL} with xz -9 -T0..."
XZ_OPT="-9 -T0" tar -cJf "/out/${TARBALL}" -C /tmp/stage "${BUNDLE_NAME}"
(cd /out && sha256sum "${TARBALL}" > SHA256SUMS.txt)

cat > /out/metadata.env <<EOF
version=${T3_VER}
node_version=${NODE_VER}
node_abi=${NODE_ABI}
bundle_name=${BUNDLE_NAME}
tarball=${TARBALL}
EOF

ls -lh "/out/${TARBALL}"
