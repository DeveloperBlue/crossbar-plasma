# Building and releasing CrossBar

User-facing install and usage docs are in the [README](../README.md). This page
is for people building from source, hacking on CrossBar, or cutting a release.

## Build from source

This branch (`crossbar-6.6`) builds against Plasma 6.6. On Ubuntu / Kubuntu
26.04 LTS:

```bash
sudo packaging/scripts/install-build-deps-ubuntu.sh
PREFIX=/opt/crossbar packaging/scripts/build.sh     # builds into build-ic/
```

Then either build a package (recommended):

```bash
packaging/scripts/build-deb.sh                      # writes dist/*.deb
sudo apt install ./dist/crossbar-plasma_*.deb
```

or install by hand:

```bash
sudo cmake --install build-ic
sudo install -D -m 0755 packaging/bin/crossbar -t /opt/crossbar/bin/
sudo install -D -m 0755 packaging/bin/crossbar-session -t /opt/crossbar/libexec/
sudo ln -sfn /opt/crossbar/bin/crossbar /usr/bin/crossbar
sudo install -D -m 0644 packaging/sessions/plasma-crossbar.desktop -t /usr/share/wayland-sessions/
sudo install -D -m 0644 packaging/etc/crossbar-session.sh /etc/xdg/plasma-workspace/env/crossbar-session.sh
```

Log out and pick **Plasma CrossBar (Wayland)**.

The package contains only what end users need: `build-deb.sh` runs
[`trim-prefix.sh`](../packaging/scripts/trim-prefix.sh), which drops developer
files (headers, CMake config), settings pages and data that stock KWin already
installs, and strips debug info. A manual `cmake --install` keeps everything.

Arch: a starter [`PKGBUILD`](../packaging/arch/PKGBUILD) is provided.

## Development loop

Packaging on every change is slow. While iterating:

- Run the autotests (see below); they need no install and no login.
- For visual checks, point a systemd drop-in at the build tree. This is
  fragile across Plasma updates, so use it for development only:

  ```bash
  mkdir -p ~/.config/systemd/user/plasma-kwin_wayland.service.d
  cat > ~/.config/systemd/user/plasma-kwin_wayland.service.d/crossbar.conf <<EOF
  [Service]
  Environment=PATH=$PWD/build-ic/bin:/usr/bin:/bin
  EOF
  systemctl --user daemon-reload
  ```

  Remove the file and log out to go back.
- Test the packaged result with the CI-built `.deb` before releasing.

The pager can be installed into your profile with
`plasmoids/com.michaelrooplall.crossbar.pager/install-user.sh`.

## Tests

| Layer | What | How |
|---|---|---|
| A + B | Column layout, navigation, and the D-Bus API on a 1-2-2-1 fixture | `testCrossbarColumnLayout` (runs in CI) |
| Smoke | Same fixture against a live session | `packaging/scripts/smoke-crossbar-dbus.sh` |
| C | Visual checklist | `packaging/scripts/verify-crossbar-visual.sh` |

Locally:

```bash
cmake -S . -B build-ic -DBUILD_TESTING=ON
cmake --build build-ic --target testCrossbarColumnLayout
dbus-run-session -- build-ic/bin/testCrossbarColumnLayout
```

Details: [VERIFICATION_PLAN.md](VERIFICATION_PLAN.md).

## CI and releases

| Workflow | Trigger | What it does |
|---|---|---|
| [`ci.yml`](../.github/workflows/ci.yml) | manual, pull requests, called by release | Build and run the autotests on `ubuntu:26.04` |
| [`release-ubuntu.yml`](../.github/workflows/release-ubuntu.yml) | tag `cb-*`, manual | Runs CI first; if it passes, builds the `.deb`. Tags also publish a GitHub Release |

Manual runs of the release workflow upload the `.deb` as a build artifact
without publishing, which is the way to test exactly what a release would ship.

To cut a release: bump [`packaging/VERSION`](../packaging/VERSION), then

```bash
git tag -s cb-0.1.0
git push origin cb-0.1.0
```

Distribution plans (PPA, COPR, rebasing onto new KWin releases) are in
[RELEASES.md](../RELEASES.md). Notes on the relationship with upstream KWin:
[UPSTREAM.md](UPSTREAM.md).
