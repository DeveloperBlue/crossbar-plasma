<p align="center">
  <img src="packaging/icons/crossbar-pager.svg" width="96" alt="CrossBar">
</p>

<h1 align="center">CrossBar</h1>

<p align="center">Crossbar-style virtual desktops for KDE Plasma.</p>

<p align="center">
  <a href="https://github.com/DeveloperBlue/crossbar-plasma/actions/workflows/release-ubuntu.yml"><img alt="Build and tests" src="https://img.shields.io/github/actions/workflow/status/DeveloperBlue/crossbar-plasma/release-ubuntu.yml?branch=crossbar&label=build%20%26%20tests"></a>
  <a href="https://github.com/DeveloperBlue/crossbar-plasma/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/DeveloperBlue/crossbar-plasma?sort=semver"></a>
  <img alt="Plasma 6.6 and 6.7" src="https://img.shields.io/badge/Plasma-6.6%20%7C%206.7-1d99f3">
  <a href="#license"><img alt="License: GPL-2.0-or-later" src="https://img.shields.io/badge/license-GPL--2.0--or--later-blue"></a>
</p>

<p align="center">
  <img src="docs/images/layout.svg" width="560" alt="Four columns of virtual desktops with heights 1, 2, 2 and 1. Left and right change column; up and down change desktop in the column.">
</p>

CrossBar lays out your virtual desktops in columns. Move left or right to switch
column, and up or down to move through the desktops in that column.

- **Crossbar-style desktops.** Columns of desktops, each with its own height
  and starting row.
- **Every column remembers.** Come back to a column and you are on the desktop
  you left it on.
- **Layout builder.** Build the layout in System Settings → Virtual Desktops.
- **CrossBar Pager.** A panel widget that shows the columns and the apps on
  each desktop.
- **Safe to try.** It installs next to stock KWin. Choose CrossBar or stock
  Plasma at the login screen whenever you log in.

CrossBar is built on a fork of [KWin](https://invent.kde.org/plasma/kwin),
Plasma's compositor.

> **About this project:** CrossBar 1.0.0 was developed with supplemental AI
> assistance and is daily driven by its maintainer on Kubuntu 26.10 (Plasma 6.7).
> Report issues for all CrossBar versions on the
> [issue tracker](https://github.com/DeveloperBlue/crossbar-plasma/issues).

## Install

CrossBar is built for one Plasma version at a time. You can
[build it yourself](docs/BUILDING.md) to match your system (Arch users can start
from the [`PKGBUILD`](packaging/arch/PKGBUILD)), and tested packages are
available for:

- Ubuntu / Kubuntu 26.04 LTS (Plasma 6.6)
- Ubuntu / Kubuntu 26.10 Interim (Plasma 6.7)

Download the `.deb` for your release from
[Releases](https://github.com/DeveloperBlue/crossbar-plasma/releases) and
install it:

```bash
sudo apt install ./crossbar-plasma_*_ubuntu26.04_amd64.deb   # 26.04 LTS
sudo apt install ./crossbar-plasma_*_ubuntu26.10_amd64.deb   # 26.10 Interim
```

apt refuses the package for the other release, so picking the wrong one is
harmless. Log out, choose **Plasma CrossBar (Wayland)** on the login screen,
and log in. To update, install a newer `.deb`; a PPA is planned.

CrossBar runs in Plasma's Wayland session; X11 is not supported.

## Using CrossBar

1. Open **System Settings → Workspace → Virtual Desktops** and build your
   layout: add or remove columns, add desktops above or below, and choose each
   column's home row.
2. Add the **CrossBar Pager** to your panel (Add Widgets → CrossBar Pager) in
   place of the stock Pager. We recommend it: the stock Pager only knows a
   plain grid, so it cannot show your columns. Right-click a column in the
   CrossBar Pager to add a column at the right end, add a desktop at the top or
   bottom of that column, or remove the desktop it shows.

<p align="center">
  <img src="docs/images/settings.png" width="640" alt="The Virtual Desktops settings page with a layout of four columns: one, two, two and one desktops.">
</p>

At your first CrossBar login your desktops are arranged into columns. They keep
their numbers (Meta+F1 …) and names.

### Getting around

| | Touchpad | Keyboard |
|---|---|---|
| Switch column | 3-finger swipe left / right | Meta+Ctrl+← / → |
| Move within the column | 3-finger swipe up / down | Meta+Ctrl+↑ / ↓ |
| Go to a desktop by number | | Meta+F1 … F4 |

Switching column takes you to the desktop you were last on in that column. At
the ends you stop, unless you turn on **Navigation wraps around** in the
Virtual Desktops settings. Touchscreens switch column with a 3-finger swipe
too. To change the shortcuts, open
**System Settings → Keyboard → Shortcuts → KWin**.

## CrossBar for every login

The login screen lets you choose CrossBar or stock Plasma whenever you log in.
To use CrossBar for every Plasma login of your user instead, including
**Plasma (Wayland)**, or if your login manager does not list the CrossBar
session:

```bash
crossbar enable      # then log out and back in
crossbar disable     # to undo
```

## Going back to stock KWin

Log out and choose **Plasma (Wayland)** (run `crossbar disable` first if you
enabled CrossBar for every login). There is nothing to undo; the CrossBar
session leaves no changes behind. Stock KWin shows your desktops as a plain
grid, and the pager shows "Not a CrossBar session". Your layout stays saved, but
if you add or remove desktops on stock, CrossBar arranges them into columns
again the next time you run it.

To remove CrossBar completely, log in to a stock session first, then run
`sudo apt remove crossbar-plasma` and remove the CrossBar Pager from your panel.

## Troubleshooting

`crossbar status` shows whether the running compositor is CrossBar and which
session you are in.

If a login fails, pick **Plasma (Wayland)** on the login screen. If you enabled
CrossBar for every login, switch to a text console (Ctrl+Alt+F3), run
`crossbar disable`, and log in again.

Report problems at the [issue tracker](https://github.com/DeveloperBlue/crossbar-plasma/issues),
including the output of `crossbar status`.

## Contributing

- [Building from source, tests, and releases](docs/BUILDING.md)
- [Tests](docs/TESTING.md)
- [Branches, backports and KWin upgrades](docs/BACKPORTING.md)
- [Distribution and release plans](RELEASES.md)

## License

GPL-2.0-or-later, the same as KWin. See [`LICENSES/`](LICENSES/).

CrossBar is an independent fork of KWin. It is not affiliated with or endorsed
by KDE.
