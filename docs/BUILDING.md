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
| A + B | Column layout, navigation, adding and removing desktops, and the D-Bus API on a 1-2-2-1 fixture | `testCrossbarColumnLayout` (runs in CI) |
| Stock | KWin's own virtual desktop tests (plain grid, removal, Rows), run against CrossBar; 11 `left()`/`right()` expectations in `testVirtualDesktop` are adjusted to CrossBar's remembered-row landing | `testVirtualDesktop`, `testVirtualDesktops` (run in CI) |
| Smoke | Same fixture against a live session | `packaging/scripts/smoke-crossbar-dbus.sh` |
| Package | Installs the `.deb` in a clean container; navigation through the real shortcut slots, the per-output D-Bus calls, the settings page (with screenshots, and driven through its accessibility tree), the CrossBar Pager on a `plasmashell` panel (cells, clicks, right-click menu) and the session launcher | `packaging/scripts/test-package.sh` (runs in CI) |
| C | Visual checklist | `packaging/scripts/verify-crossbar-visual.sh` |

Locally:

```bash
cmake -S . -B build-ic -DBUILD_TESTING=ON
cmake --build build-ic --target testCrossbarColumnLayout testVirtualDesktop testVirtualDesktops
dbus-run-session -- build-ic/bin/testCrossbarColumnLayout
dbus-run-session -- build-ic/bin/testVirtualDesktop
QT_QPA_PLATFORM=offscreen dbus-run-session -- build-ic/bin/testVirtualDesktops
```

The package test changes system files, so run it in a throwaway container:

```bash
docker run --rm -v "$PWD":/src ubuntu:26.10 \
  /src/packaging/scripts/test-package.sh /src/dist/crossbar-plasma_*.deb /src/package-test-out
```

Details: [VERIFICATION_PLAN.md](VERIFICATION_PLAN.md).

## CI and releases

| Workflow | Trigger | What it does |
|---|---|---|
| [`ci.yml`](../.github/workflows/ci.yml) | manual, pull requests, called by release | Build, run the autotests, build the `.deb`, then install and test it in a fresh container (results and settings-page screenshots in the `package-test-*` artifact). Pull requests build on the branch's own Ubuntu release (`ubuntu:26.10` on `crossbar`, `ubuntu:26.04` on `plasma-6.6`) |
| [`release-ubuntu.yml`](../.github/workflows/release-ubuntu.yml) | tag `cb-*`, manual | For each row (26.10 / Plasma 6.7 from `crossbar`, 26.04 LTS / Plasma 6.6 from `plasma-6.6`), runs CI (build, autotests, package test). Tags publish one GitHub Release with the exact `.deb` files the package test installed |

The release workflow lives on `crossbar` and builds both branches. Manual runs
leave the tested `.deb` files as `ci-deb-*` artifacts without publishing; install
those to try exactly what a release would ship. A manual run builds the 6.6 row from
the `lts-ref` input (default: branch `plasma-6.6`).

### Branches

| Branch | KWin | Ubuntu | Role |
|---|---|---|---|
| `crossbar` | newest supported (6.7) | 26.10 | Development: new work lands here first |
| `plasma-6.6` | 6.6 | 26.04 LTS | Maintenance: gets finished changes from `crossbar` |

Each branch is one pinned KWin release with the CrossBar commits on top. They
never merge into each other, because that would bring in the other KWin
version. Short-lived feature branches go into `crossbar` through a pull request.

When a new Plasma version comes out (for example 6.8):

1. If the current one stays supported, keep it as a branch:
   `git branch crossbar-6.7 crossbar`.
2. Rebase `crossbar` onto the new KWin release tag.
3. Add a row to the matrix in `release-ubuntu.yml`, and set each branch's
   `ci.yml` defaults to its Ubuntu release.

Remove a branch from the matrix when its Ubuntu release reaches end of support.

### Keeping the branches in sync

Develop on `crossbar`, then cherry-pick each change onto `plasma-6.6`. Files
outside `src/` and `autotests/` (packaging, pager, docs, CI) normally apply
unchanged. KWin code may need adapting, because 6.6 has a single current
desktop (no per-output virtual desktops) and a single `SlideEffect` (no
`SlideEffectScreen`). See [PORT_PLASMA_6_6_LTS.md](PORT_PLASMA_6_6_LTS.md).

Keep these different per branch: the KWin version in `CMakeLists.txt`, the
`ubuntu:` image and labels in `ci.yml` defaults, and `PROJECT_DEP_VERSION` on
`plasma-6.6` (Ubuntu 26.04 ships some Plasma libraries at 6.6.4).

### Cutting a release

Bump [`packaging/VERSION`](../packaging/VERSION) on both branches, then tag
both. Push the 6.6 tag first: the release for `cb-X` builds the 6.6 package
from `plasma6.6/cb-X`, and that tag does not match `cb-*`, so it starts no
workflow of its own.

```bash
git tag -s plasma6.6/cb-0.1.0 plasma-6.6
git tag -s cb-0.1.0 crossbar
git push origin plasma6.6/cb-0.1.0
git push origin cb-0.1.0
```

Distribution plans (PPA, COPR, rebasing onto new KWin releases) are in
[RELEASES.md](../RELEASES.md). Notes on the relationship with upstream KWin:
[UPSTREAM.md](UPSTREAM.md).
