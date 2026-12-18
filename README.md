# T3 Code — Void Linux `x86_64-musl` GitHub Actions Builder (Slim v2.1.0)

Builds a **minimal, Void `x86_64-musl`-only release archive (`.tar.xz`)** of [pingdotgg/t3code](https://github.com/pingdotgg/t3code) in GitHub Actions inside `ghcr.io/void-linux/void-buildroot-musl:latest`.

## What changed in v2.1.0 (Size Optimization)

- **Uses Void Linux system `nodejs`**: No bundled 110 MB Node.js binary; `node-pty` is compiled directly against Void's `x86_64-musl` `nodejs` package ABI.
- **Void `x86_64-musl` only**: Strips all Windows, macOS, ARM, 32-bit, and glibc-only prebuilds/packages from `node_modules`.
- **Strips non-runtime bloat**: Removes `*.map`, `*.d.ts`, C/C++ build objects (`obj.target`, `*.o`, `*.a`), tests, docs, and strips ELF debug symbols from `.node` binaries.
- **Ultra compression (`.tar.xz`)**: Compresses with `xz -9 -T0` instead of `gzip` for the smallest possible download on metered connections.

## 1. Build in GitHub Actions

1. Replace the files in your builder repository with this archive and push.
2. Open **Actions -> Build T3 Code (Void x86_64-musl) -> Run workflow**.
3. Optional inputs:
   - `t3_ref`: upstream branch or tag in `pingdotgg/t3code` (default: `main`).
   - `with_resource_monitor`: also compile the optional Rust process telemetry binary (default: `false`).
   - `publish_release`: automatically create a GitHub Release with the `.tar.xz` and `SHA256SUMS.txt` (default: `true`).

## 2. Install on your Void Linux musl laptop

Make sure Void's `nodejs` package is installed (`doas xbps-install -Su nodejs`), then download `t3code-void-musl-<version>-x86_64.tar.xz` from Releases and run:

```sh
tar -xJf t3code-void-musl-*-x86_64.tar.xz
cd t3code-void-musl-*
./install.sh
```

Launch T3 Code:

```sh
t3               # Start server and open web UI
t3 serve         # Headless server on port 3773
t3-desktop       # Open in a dedicated browser app window (also in GNOME Apps)
```

Optional Void `runit` background service (uses `doas`):

```sh
./runit/install-runit-service.sh
```

Uninstall (keeps `~/.t3/userdata` unless `--purge` is passed):

```sh
~/.local/share/t3code/uninstall.sh
```
