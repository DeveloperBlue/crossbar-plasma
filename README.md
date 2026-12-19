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

> **Status:** early release. This is the Plasma 6.6 LTS build (KWin 6.6.7),
> for Ubuntu 26.04 LTS. The Plasma 6.7 build for Ubuntu 26.10 lives on the
> `crossbar` branch.

## Requirements

- KDE Plasma 6.6, on Wayland (X11 is not supported). The package must match
  the installed Plasma version.
- Ubuntu / Kubuntu 26.04 LTS, amd64. Other distributions: see
  [Building](docs/BUILDING.md).
- With several monitors, all of them switch desktops together: Plasma 6.6
  has no per-monitor virtual desktops.

## Install

Download the latest `.deb` from [Releases](https://github.com/DeveloperBlue/crossbar-plasma/releases), then:

```bash
sudo apt install ./crossbar-plasma_*.deb
```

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
   Pager) in place of the stock Pager.

A fresh install behaves like an ordinary grid of desktops, except that every
column remembers its own row. Nothing changes shape until you build a layout.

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

Your layout stays saved. Stock KWin ignores it and shows the same desktops as
a plain grid, so neighbours may differ. If you add or remove desktops while on
stock, the saved CrossBar layout no longer matches and is discarded the next
time you run CrossBar. The pager shows "Not a CrossBar session" under stock
KWin.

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
- [Distribution and release plans](RELEASES.md)
- [Relationship with upstream KWin](docs/UPSTREAM.md)

## License

GPL-2.0-or-later, the same as KWin. See [`LICENSES/`](LICENSES/).
