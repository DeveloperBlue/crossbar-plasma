# Building and releasing CrossBar

User-facing install and usage docs are in the [README](../README.md). This page
is for people building from source, hacking on CrossBar, or cutting a release.

## Build from source

CrossBar is a full KWin build, so it must match the installed Plasma version.
Build from the branch for your release:

| Branch | Based on | For |
|---|---|---|
| `crossbar` | KWin 6.7.5 | Ubuntu / Kubuntu 26.10 (Plasma 6.7) |
| `plasma-6.6` | KWin 6.6.7 | Ubuntu / Kubuntu 26.04 LTS (Plasma 6.6) |

On Ubuntu / Kubuntu:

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

Log out and pick **Plasma CrossBar (Wayland)**. This does not install the
CrossBar Pager or its icon; run
`plasmoids/com.michaelrooplall.crossbar.pager/install-user.sh` to add them to
your profile.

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

| Where | What |
|---|---|
| Build job | `testCrossbarColumnLayout` (the feature), plus KWin's own `testVirtualDesktop` and `testVirtualDesktops` run against CrossBar |
| Package test | Installs the `.deb` in a clean container and tests the installed result: navigation, settings page, pager on a panel, session launcher |
| By hand | Login screen, real session, two monitors, animation: once per Plasma series |

The build job and the package test run in CI. What each stage checks, how to
run them locally, and what stays manual: [TESTING.md](TESTING.md).

## CI and releases

| Workflow | Trigger | What it does |
|---|---|---|
| [`ci.yml`](../.github/workflows/ci.yml) | manual, pull requests, called by release | Build, run the autotests, build the `.deb`, then install and test it in a fresh container (results and settings-page screenshots in the `package-test-*` artifact). Pull requests build on the branch's own Ubuntu release (`ubuntu:26.10` on `crossbar`, `ubuntu:26.04` on `plasma-6.6`) |
| [`release-ubuntu.yml`](../.github/workflows/release-ubuntu.yml) | tag `crossbar-*`, manual | For each row (26.10 / Plasma 6.7 from `crossbar`, 26.04 LTS / Plasma 6.6 from `plasma-6.6`), runs CI (build, autotests, package test). Tags publish one GitHub Release with the exact `.deb` files the package test installed |

Neither workflow runs on a plain push (the KWin build is expensive). Start one
with `gh workflow run release-ubuntu.yml -R <your-fork> --ref crossbar`.

The release workflow lives on `crossbar` and builds both branches. Manual runs
leave the tested `.deb` files as `ci-deb-*` artifacts without publishing; install
those to try exactly what a release would ship. A manual run builds the 6.6 row from
the `lts-ref` input (default: branch `plasma-6.6`).

### Branches

`crossbar` is development (newest KWin); each supported LTS has a
`plasma-<ver>` branch. How changes move between them, KWin point-release and
series upgrades, new LTS branches, and the known conflicts:
[BACKPORTING.md](BACKPORTING.md).

### Cutting a release

On both branches, set the new version in
[`packaging/VERSION`](../packaging/VERSION), `pkgver` in
[`packaging/arch/PKGBUILD`](../packaging/arch/PKGBUILD) (leave `_kwinver` alone on
`plasma-6.6`) and `X-KDE-PluginInfo-Version` in
[`packaging/sessions/plasma-crossbar.desktop`](../packaging/sessions/plasma-crossbar.desktop).
The package name, the `crossbar --version` output and the pager's About page all
come from `packaging/VERSION`. Then tag both. Push the 6.6 tag first: the
release for `crossbar-X` builds the 6.6 package from `plasma6.6/crossbar-X`, and
that tag does not match `crossbar-*`, so it starts no workflow of its own.

```bash
git tag -s plasma6.6/crossbar-1.0.0 plasma-6.6
git tag -s crossbar-1.0.0 crossbar
git push origin plasma6.6/crossbar-1.0.0
git push origin crossbar-1.0.0
```

Distribution plans (PPA, COPR, rebasing onto new KWin releases) are in
[RELEASES.md](../RELEASES.md). CrossBar is a fork of
[KDE KWin](https://invent.kde.org/plasma/kwin); to contribute see
[CONTRIBUTING.md](../CONTRIBUTING.md).
