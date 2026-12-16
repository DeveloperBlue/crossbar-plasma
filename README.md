# Independent Columns

Plasma virtual desktops where **each column has its own height and home
desktop** — a KWin fork plus Virtual Desktops KCM, with an optional pager
plasmoid.

This is not a stock KWin drop-in effect. You run a **parallel compositor**
under `/opt/independent-columns`; distro `kwin-wayland` stays installed for
easy rollback.

## Requirements

- **KDE Plasma 6.7+** on **Wayland** (X11 is unsupported for this fork).
- Distro packages that match the build — start with **Ubuntu / Kubuntu 26.10**
  (Plasma/KWin **6.7.5**, Qt **6.11**).
- Stock `kwin-wayland` remains installed; Independent Columns does not
  `Conflicts:` it.

## Choose a method

Preferred order: **apt repo (PPA)** → other package feeds → GitHub `.deb` →
source. Every method needs the **post-install** step below (or the SDDM
session).

### Ubuntu / Kubuntu — apt (recommended)

Add the PPA once, then install like any other package. Later
`sudo apt update && sudo apt upgrade` picks up new Independent Columns
builds when we publish them.

Commands are **illustrative** until the Launchpad PPA exists (replace the
PPA name with the real one):

```bash
sudo add-apt-repository ppa:EXAMPLE/independent-columns
sudo apt update
sudo apt install independent-columns-kwin
independent-columns-enable
# log out and back in — or pick "Plasma (Independent Columns)" at login
```

Apt does **not** shop around for “the best distro.” You are already on
Ubuntu 26.10 (or 24.04, …); the PPA serves the pocket for **that**
release codename. We publish one package build per Ubuntu series we
support. That series already pins Plasma/KWin/Qt — you are not choosing a
KWin version separately. Packager side: rebuild when that series’ KWin
moves; user side: stay on your Ubuntu release and upgrade.

Same idea elsewhere later: Fedora COPR / Arch AUR — enable that feed once,
then the distro’s upgrade tool.

### Ubuntu / Kubuntu — GitHub `.deb` (no auto-update)

Prebuilt `.deb`s are attached to GitHub Releases (`ic-*` tags). Fine for
trying a build or if you will not add a PPA — but **`apt upgrade` will not
refresh Independent Columns**; you re-download when you want a newer
release.

```bash
# Download the .deb built for your Ubuntu release (e.g. 26.10), then:
sudo apt install ./independent-columns-kwin_*.deb
independent-columns-enable
```

### Arch Linux (AUR-style PKGBUILD)

Starter PKGBUILD: [`packaging/arch/PKGBUILD`](packaging/arch/PKGBUILD).
Point `url=` at your fork, then `makepkg -si`. Same enable / session flow.

### Fedora / openSUSE / Nix

Not packaged yet. Use **Build from source**, or a future COPR/OBS. See
[`RELEASES.md`](RELEASES.md).

### Build from source (any Plasma 6.7+ distro)

```bash
# Clone your fork of this branch (independent-columns), then:
sudo packaging/scripts/install-build-deps-ubuntu.sh   # Ubuntu/Kubuntu

PREFIX=/opt/independent-columns packaging/scripts/build.sh
sudo cmake --install build-ic
sudo mkdir -p /opt/independent-columns/libexec /opt/independent-columns/bin
sudo install -m 0755 packaging/bin/independent-columns-enable \
  packaging/bin/independent-columns-disable \
  packaging/bin/independent-columns-status \
  /opt/independent-columns/bin/
sudo install -m 0755 packaging/bin/independent-columns-session \
  /opt/independent-columns/libexec/
sudo ln -sfn /opt/independent-columns/bin/independent-columns-{enable,disable,status} /usr/bin/
sudo install -m 0644 packaging/sessions/plasma-independent-columns.desktop \
  /usr/share/wayland-sessions/

independent-columns-enable
```

For day-to-day hacking you can point the enable drop-in at a **build tree**
instead of `/opt` (set `INDEPENDENT_COLUMNS_PREFIX` to your `build/bin`
parent layout, or write a PATH-only systemd drop-in as in development).

### Dev overlay (no package)

```bash
mkdir -p ~/.config/systemd/user/plasma-kwin_wayland.service.d
cat > ~/.config/systemd/user/plasma-kwin_wayland.service.d/independent-columns.conf <<EOF
[Service]
Environment=PATH=$PWD/build-ic/bin:/usr/bin:/bin
EOF
systemctl --user daemon-reload
```

Log out/in. Fragile across Plasma updates — prefer the `/opt` package for
daily driving.

## After installing

Every method needs this once (session entry does it for you):

```bash
independent-columns-enable
# log out and back in
```

Check:

```bash
independent-columns-status
```

You want `columnRows` present on the VirtualDesktopManager D-Bus interface.

### Rollback

```bash
independent-columns-disable
# log out and back in  → stock KWin
```

Or pick the normal **Plasma (Wayland)** session after disable.

### Updates

| How you installed | How you update |
|---|---|
| PPA (or COPR/AUR) | Normal `apt`/`dnf`/`pacman` upgrade — after we publish |
| GitHub `.deb` only | Download a newer release `.deb` and install again |
| Source / dev overlay | Pull, rebase, rebuild |

Stock archive `kwin-wayland` upgrading still does not rebuild our fork; the
PPA path only helps once **we** upload a matching build for your Ubuntu
series. Details: [`RELEASES.md`](RELEASES.md).

## Pager plasmoid

Stock Plasma Pager does not understand irregular columns. Sibling repo
**independent-columns-pager** (CI checks out
`$GITHUB_REPOSITORY_OWNER/independent-columns-pager` when present):

```bash
cd /path/to/independent-columns-pager && ./install.sh
```

Panel → Add Widgets → **Independent Columns Pager**. Remove the stock Pager
if you do not want both.

Release `.deb`s include the plasmoid when the pager repo is available to CI
(`OWNER/independent-columns-pager`).

## First run

1. **System Settings → Workspace → Virtual Desktops** — use the column
   strip builder (add/remove columns, add desktops above/below, set home).
2. Put the **Independent Columns Pager** on a panel.
3. Navigate: horizontal motion changes column; vertical motion changes
   desktop **within** that column.

## CI / releases

| Workflow | Trigger | What it does |
|---|---|---|
| [`.github/workflows/ci.yml`](.github/workflows/ci.yml) | push / PR | Build on `ubuntu:26.10` |
| [`.github/workflows/release-ubuntu.yml`](.github/workflows/release-ubuntu.yml) | tag `ic-*` or manual | Build `.deb`, attach to GitHub Release |

Tag a release:

```bash
git tag ic-0.1.0
git push origin ic-0.1.0
```

Bump [`packaging/VERSION`](packaging/VERSION) when you cut a release.

Publishing to a Launchpad PPA / Fedora COPR is optional and not wired yet —
artifacts on GitHub Releases are the first ship channel. Notes and the full
target matrix: [`RELEASES.md`](RELEASES.md).

## What this is / is not

| | |
|---|---|
| **Is** | KWin fork + KCM; parallel install under `/opt` |
| **Is not** | A KWin script/effect you enable in Desktop Effects |
| **Is not** | One AppImage for every distro (wrong ABI layer) |
| **Upstream** | [docs/UPSTREAM.md](docs/UPSTREAM.md) · invent.kde.org/plasma/kwin |

## License

Same as KWin: GPL-2.0-or-later (see [`LICENSES/`](LICENSES/)).
