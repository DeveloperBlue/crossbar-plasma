# KWin CrossBar

Cross-bar style virtual desktops. Columns move independently.

A KWin fork plus Virtual Desktops KCM (settings panel), with the
**CrossBar Pager** plasmoid bundled (add it to a panel if you want it).

This is not a stock KWin drop-in effect. You run a **parallel compositor**
under `/opt/crossbar`; distro `kwin-wayland` stays installed for easy
rollback.

## Requirements

- **KDE Plasma 6.7+** on **Wayland** (X11 is unsupported for this fork).
- Distro packages that match the build — start with **Ubuntu / Kubuntu 26.10**
  (Plasma/KWin **6.7.5**, Qt **6.11**).
- Stock `kwin-wayland` remains installed; CrossBar does not `Conflicts:` it.

## Choose a method

Preferred order: **apt repo (PPA)** → other package feeds → GitHub `.deb` →
source. Every method ends the same way: log out and pick the
**Plasma CrossBar (Wayland)** session (see **After installing**).

### Ubuntu / Kubuntu — apt (recommended)

Add the PPA once, then install like any other package. Later
`sudo apt update && sudo apt upgrade` picks up new CrossBar builds when we
publish them.

Commands are **illustrative** until the Launchpad PPA exists (replace the
PPA name with the real one):

```bash
sudo add-apt-repository ppa:EXAMPLE/crossbar
sudo apt update
sudo apt install crossbar-kwin
# log out, pick "Plasma CrossBar (Wayland)" at the login screen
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

Prebuilt `.deb`s are attached to GitHub Releases (`cb-*` tags). Fine for
trying a build or if you will not add a PPA — but **`apt upgrade` will not
refresh CrossBar**; you re-download when you want a newer release.

```bash
# Download the .deb built for your Ubuntu release (e.g. 26.10), then:
sudo apt install ./crossbar-kwin_*.deb
# log out, pick "Plasma CrossBar (Wayland)" at the login screen
```

### Arch Linux (AUR-style PKGBUILD)

Starter PKGBUILD: [`packaging/arch/PKGBUILD`](packaging/arch/PKGBUILD).
Point `url=` at your fork, then `makepkg -si`. Same session flow.

### Fedora / openSUSE / Nix

Not packaged yet. Use **Build from source**, or a future COPR/OBS. See
[`RELEASES.md`](RELEASES.md).

### Build from source (any Plasma 6.7+ distro)

```bash
# Clone your fork (branch: crossbar), then:
sudo packaging/scripts/install-build-deps-ubuntu.sh   # Ubuntu/Kubuntu

PREFIX=/opt/crossbar packaging/scripts/build.sh
sudo cmake --install build-ic
sudo mkdir -p /opt/crossbar/libexec /opt/crossbar/bin
sudo install -m 0755 packaging/bin/crossbar-enable \
  packaging/bin/crossbar-disable \
  packaging/bin/crossbar-status \
  /opt/crossbar/bin/
sudo install -m 0755 packaging/bin/crossbar-session \
  /opt/crossbar/libexec/
sudo ln -sfn /opt/crossbar/bin/crossbar-{enable,disable,status} /usr/bin/
sudo install -m 0644 packaging/sessions/plasma-crossbar.desktop \
  /usr/share/wayland-sessions/
sudo install -D -m 0644 packaging/etc/crossbar-session.sh \
  /etc/xdg/plasma-workspace/env/crossbar-session.sh
# log out, pick "Plasma CrossBar (Wayland)" at the login screen
```

For day-to-day hacking you can point the enable drop-in at a **build tree**
instead of `/opt` (set `CROSSBAR_PREFIX`, or write a PATH-only systemd
drop-in as in development).

### Dev overlay (no package)

```bash
mkdir -p ~/.config/systemd/user/plasma-kwin_wayland.service.d
cat > ~/.config/systemd/user/plasma-kwin_wayland.service.d/crossbar.conf <<EOF
[Service]
Environment=PATH=$PWD/build-ic/bin:/usr/bin:/bin
EOF
systemctl --user daemon-reload
```

Log out/in. Fragile across Plasma updates — prefer the `/opt` package for
daily driving.

## After installing

1. Log out.
2. At the login screen, pick **Plasma CrossBar (Wayland)** and log in.

That is all. The session writes nothing persistent: its compositor override
lives in `$XDG_RUNTIME_DIR` and disappears at logout. SDDM remembers your last
session, so you stay on CrossBar until you choose otherwise.

Check (inside a CrossBar session):

```bash
crossbar-status
```

You want `columnRows` present on the VirtualDesktopManager D-Bus interface and
`running:` pointing at `/opt/crossbar/bin/kwin_wayland`.

A fresh install behaves like a plain grid of virtual desktops, except each
column remembers its own row when you move left or right. To build irregular
columns, open **System Settings → Virtual Desktops**.

### Going back to stock KWin

Log out and pick **Plasma (Wayland)**. Nothing to undo.

Your CrossBar layout is stored in `~/.config/kwinrc`. Stock KWin ignores it and
re-flows the same desktops into a plain grid using the desktop count and row
count, so neighbours may change. If you add or remove desktops while on stock,
the saved CrossBar layout no longer matches and is discarded the next time
CrossBar runs.

### Advanced: CrossBar in every login

If your login manager does not list the CrossBar session, or you want CrossBar
for every Plasma login of your user (including "Plasma (Wayland)"):

```bash
crossbar-enable
# log out and back in
```

Undo with `crossbar-disable` and a logout. Do not use this if you want the
login screen to choose between CrossBar and stock.

### Updates

| How you installed | How you update |
|---|---|
| PPA (or COPR/AUR) | Normal `apt`/`dnf`/`pacman` upgrade — after we publish |
| GitHub `.deb` only | Download a newer release `.deb` and install again |
| Source / dev overlay | Pull, rebase, rebuild |

Stock archive `kwin-wayland` upgrading still does not rebuild our fork; the
PPA path only helps once **we** upload a matching build for your Ubuntu
series. Details: [`RELEASES.md`](RELEASES.md).

## CrossBar Pager

Stock Plasma Pager does not understand irregular columns. The CrossBar
Pager lives in-tree at
[`plasmoids/com.michaelrooplall.crossbar.pager/`](plasmoids/com.michaelrooplall.crossbar.pager/)
(`Id`: `com.michaelrooplall.crossbar.pager`) and is bundled in release `.deb`s.

**From a package install:** Add Widgets → **CrossBar Pager** (already on disk).

**From a source / overlay build:**

```bash
plasmoids/com.michaelrooplall.crossbar.pager/install-user.sh
```

Panel → Add Widgets → **CrossBar Pager**. Remove the stock Pager if you do
not want both.

## First run

1. **System Settings → Workspace → Virtual Desktops** — use the column
   strip builder (add/remove columns, add desktops above/below, set home).
2. Put the **CrossBar Pager** on a panel.
3. Navigate: horizontal motion changes column; vertical motion changes
   desktop **within** that column.

## CI / releases

| Workflow | Trigger | What it does |
|---|---|---|
| [`.github/workflows/ci.yml`](.github/workflows/ci.yml) | manual / PR / tag `cb-*` | Build + Layers A+B on `ubuntu:26.10` |
| [`.github/workflows/release-ubuntu.yml`](.github/workflows/release-ubuntu.yml) | tag `cb-*` or manual | Build `.deb`, attach to GitHub Release |

Tag a release:

```bash
git tag cb-0.1.0
git push origin cb-0.1.0
```

Bump [`packaging/VERSION`](packaging/VERSION) when you cut a release.

Publishing to a Launchpad PPA / Fedora COPR is optional and not wired yet —
artifacts on GitHub Releases are the first ship channel. Notes and the full
target matrix: [`RELEASES.md`](RELEASES.md).

## What this is / is not

| | |
|---|---|
| **Is** | KWin fork + KCM; parallel install under `/opt/crossbar` |
| **Is not** | A KWin script/effect you enable in Desktop Effects |
| **Is not** | One AppImage for every distro (wrong ABI layer) |
| **Upstream** | [docs/UPSTREAM.md](docs/UPSTREAM.md) · invent.kde.org/plasma/kwin |

## License

Same as KWin: GPL-2.0-or-later (see [`LICENSES/`](LICENSES/)).
