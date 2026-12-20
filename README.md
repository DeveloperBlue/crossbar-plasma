# CrossBar

Crossbar-style virtual desktops for KDE Plasma.

CrossBar arranges your virtual desktops in independent columns, like the
cross-bar menu on a game console: each column has its own height and remembers
its own position. Move left or right to change column; move up or down to
change desktop inside the column you are in. It is built on a fork of
[KWin](https://invent.kde.org/plasma/kwin), Plasma's compositor.

- **Irregular layouts.** Columns can have different heights, for example
  1-2-2-1, and each column can start at a different row.
- **Per-column memory.** Going back to a column returns you to the desktop you
  last used there.
- **Layout builder.** Design the layout in System Settings → Virtual Desktops.
- **CrossBar Pager.** A panel widget that shows the columns and the apps on
  each desktop.
- **Safe to try.** It installs next to stock KWin. Pick it or stock Plasma at
  the login screen, every time.

> **Status:** early release. Tested on Ubuntu 26.10 (Plasma 6.7.5). The
> Ubuntu 26.04 LTS build (Plasma 6.6.7) passes the automated checks; desktop
> testing on 26.04 is in progress.

## Requirements

- KDE Plasma on Wayland (X11 is not supported), amd64.
- One of these Ubuntu / Kubuntu releases. Each has its own package, because a
  CrossBar build only runs on the Plasma version it was built for:

  | Ubuntu / Kubuntu | Plasma | Package name ends in |
  |---|---|---|
  | 26.04 LTS | 6.6 | `_ubuntu26.04_amd64.deb` |
  | 26.10 | 6.7 | `_ubuntu26.10_amd64.deb` |

- Other distributions: see [Building](docs/BUILDING.md).

On Plasma 6.6 all monitors switch desktops together, because 6.6 has no
per-monitor virtual desktops.

## Install

Download the `.deb` for your release from [Releases](https://github.com/DeveloperBlue/crossbar-plasma/releases), then:

```bash
# Ubuntu / Kubuntu 26.04 LTS
sudo apt install ./crossbar-plasma_*_ubuntu26.04_amd64.deb

# Ubuntu / Kubuntu 26.10
sudo apt install ./crossbar-plasma_*_ubuntu26.10_amd64.deb
```

apt refuses the package for the other release, so picking the wrong one is
harmless.

Log out, choose **Plasma CrossBar (Wayland)** on the login screen, and log in.
That's it. Your login screen remembers your last choice.

A PPA with automatic updates is planned. Until then, install a newer `.deb` to
update. Arch users can start from the
[`PKGBUILD`](packaging/arch/PKGBUILD).

## Using CrossBar

1. Open **System Settings → Workspace → Virtual Desktops** and build your
   layout: add or remove columns, add desktops above or below, and choose each
   column's home row.
2. Optionally add the **CrossBar Pager** to a panel (Add Widgets → CrossBar
   Pager) in place of the stock Pager. Right-click a column in the pager to
   add a column at the right end, add a desktop at the top or bottom of that
   column, or remove the desktop it shows.

At your first CrossBar login, your desktops are arranged into columns in
order: each column holds as many desktops as your grid had rows, with its home
row on top. With a single row nothing visibly changes. With more rows some
desktops move to a different place, but they keep their numbers (Meta+F1 …)
and names. Every column remembers its own row.

### Navigation

These are KWin's usual gestures and shortcuts. You can rebind shortcuts under
**System Settings → Keyboard → Shortcuts → KWin**.

| Input | Action |
|---|---|
| Touchpad: 3 or 4 fingers left / right | Desktop to the right / left |
| Touchpad: 3 fingers up / down | Desktop below / above |
| Touchpad: 4 fingers up / down | Overview / Grid View |
| Touchscreen: 3 fingers left / right | Desktop to the right / left |
| Meta+Ctrl+arrows | Switch one desktop in that direction |
| Meta+F1 … F4 (or Ctrl+F1 … F4) | Switch to desktop 1 … 4 |
| Meta+Alt+scroll | Next / previous desktop |

Swipes follow your fingers, so swiping left reveals the desktop on the right.
Swipe past about a quarter of the distance to switch, or it springs back.

What CrossBar changes:

- **Left / right** goes to the desktop you last used in the target column, not
  the same row you are leaving. If that column has no desktop at that row, the
  nearest one in the column is used.
- **Up / down** stays in the current column and skips empty cells.
- At an edge nothing happens, unless **Navigation wraps around** is enabled in
  the Virtual Desktops settings (off by default).

## Going back to stock KWin

Log out and choose **Plasma (Wayland)**. There is nothing to undo; the CrossBar
session leaves no changes behind.

Your layout stays saved. Stock KWin ignores it and shows your desktops as a
plain grid, in their usual order and with your own number of rows; CrossBar
does not change either. If you add or remove desktops while on stock, the
saved CrossBar layout no longer matches; the next time you run CrossBar it
arranges your desktops into columns again, as on your first login. The pager
shows "Not a CrossBar session" under stock KWin.

To remove CrossBar completely, log in to a stock session first, then:

```bash
sudo apt remove crossbar-plasma
```

and remove the CrossBar Pager from your panel.

## Advanced: CrossBar in every login

If your login manager does not list the CrossBar session, or you want CrossBar
for all Plasma logins of your user, including "Plasma (Wayland)":

```bash
crossbar enable      # then log out and back in
crossbar disable     # to undo
```

Use this only if you do not want the login screen to choose between CrossBar
and stock.

## Troubleshooting

`crossbar status` shows whether the running compositor is CrossBar, which
session you are in, and whether the always-on mode is enabled.

If a login fails, pick **Plasma (Wayland)** on the login screen. If you used
the always-on mode, switch to a text console (Ctrl+Alt+F3), run
`crossbar disable`, and log in again.

Report problems at the project's [issue tracker](https://github.com/DeveloperBlue/crossbar-plasma/issues), including the
output of `crossbar status`.

## Contributing

- [Building from source, tests, and releases](docs/BUILDING.md)
- [Tests](docs/TESTING.md)
- [Branches, backports and KWin upgrades](docs/BACKPORTING.md)
- [Distribution and release plans](RELEASES.md)

## License

GPL-2.0-or-later, the same as KWin. See [`LICENSES/`](LICENSES/).
