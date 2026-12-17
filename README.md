# T3 Code — Void Linux `x86_64-musl` GitHub Actions Builder

Builds a **self-contained, zero-compile `x86_64-musl` release tarball** of [pingdotgg/t3code](https://github.com/pingdotgg/t3code) in GitHub Actions inside `ghcr.io/void-linux/void-buildroot-musl:latest`.

## Why this workflow?

- **Zero compilation on your laptop**: GitHub Actions compiles `apps/server`, `apps/web`, and native `node-pty` inside a Void Linux musl container.
- **Zero `xbps-install` conflicts**: The release tarball bundles a standalone musl Node.js runtime (`unofficial-builds.nodejs.org`) that links only against Void's base `libc.so`, `libstdc++.so.6`, and `libgcc_s.so.1`, so it installs cleanly even without touching system `xbps` packages.
- **Metered-connection friendly**: You only download one compressed release tarball instead of cloning the monorepo and pulling hundreds of MB of `node_modules`.

## 1. Build in GitHub Actions

1. Push the contents of this archive to a GitHub repository (for example `t3code-void-musl`).
2. Open **Actions -> Build T3 Code (Void x86_64-musl) -> Run workflow**.
3. Optional inputs:
   - `t3_ref`: upstream branch or tag in `pingdotgg/t3code` (default: `main`).
   - `with_resource_monitor`: also compile the optional Rust process telemetry binary (default: `false`).
   - `publish_release`: automatically create a GitHub Release with the `.tar.gz` and `SHA256SUMS.txt` (default: `true`).

## 2. Install on your Void Linux musl laptop

Download `t3code-void-musl-<version>-x86_64.tar.gz` from the GitHub Release (or workflow artifact), then run:

```sh
tar -xzf t3code-void-musl-*-x86_64.tar.gz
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
