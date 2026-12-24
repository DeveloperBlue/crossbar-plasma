# Distribution and release notes

How CrossBar is shipped, and what is planned. The release steps themselves
(branches, tags, workflows) are in [docs/BUILDING.md](docs/BUILDING.md).

## What we ship

One `.deb` per Ubuntu release, with the custom KWin (`libkwin`, `kwin_wayland`,
the Virtual Desktops settings page) and the CrossBar Pager plasmoid. The patch
is small, but layout state lives in `libkwin`, so users must run our
compositor, not a plasmoid-only install. The stock Plasma Pager does not
understand irregular columns, so the custom pager ships with it.

A build only runs on the Plasma version it was built against, so each release
gets its own package, built against that Ubuntu release's Qt, Frameworks and
Plasma:

| Ubuntu / Kubuntu | Plasma | Branch |
|---|---|---|
| 26.10 | 6.7 | `crossbar` |
| 26.04 LTS | 6.6 | `plasma-6.6` |

Kubuntu and Ubuntu of the same release share the same `kwin`, Qt and KF
packages, so there is no separate Kubuntu build. GNOME on Ubuntu (Mutter) is
not a target.

## Install model

A **parallel prefix package** under `/opt/crossbar`. Stock `kwin-wayland` stays
installed. Users pick **Plasma CrossBar (Wayland)** at login and go back by
picking **Plasma (Wayland)**. The CrossBar session writes nothing persistent: a
runtime-dir drop-in plus a session-gated env script in
`/etc/xdg/plasma-workspace/env/`. `crossbar enable` / `crossbar disable` remain
as an advanced always-on mode.

A package that replaces stock `kwin-wayland` (`Conflicts:`) is not planned.
Session-picker installs fail softer, and rollback is just picking the stock
session.

## How users get updates

Today: new `crossbar-*` assets on GitHub Releases, installed by hand. Archive KWin
updates do not rebuild `/opt/crossbar`, and the `Depends` pin keeps apt from
leaving a skewed install (a Plasma point release within the series is fine; a
new series needs a new package).

Planned:

- **PPA** (Launchpad) so `apt upgrade` picks up new builds. It needs a signing
  key and an account, and the key must never be in the repo (use Actions
  secrets); a leaked key lets someone ship a trojaned `kwin_wayland` under our
  name.
- **COPR / AUR** for Fedora and Arch, when someone asks. Arch has a starter
  `PKGBUILD`.
- **Maintainer update pipeline:** watch upstream KWin tags and Ubuntu's `kwin`
  versions, rebase `crossbar`, resolve conflicts, build, package-test, and
  publish only on green. Until then, updates are manual: rebase, fix, build,
  test, publish.

If the project is abandoned, the rollback is to pick the stock session or
remove the package. Document end of life when it happens.

## Known limits

- Adding a desktop through `createDesktop` or the Wayland protocol (the stock
  pager, Overview, scripts) only says "at position N", so CrossBar puts it
  above the desktop at N, in that column, or in a new column when appended.
  Use the settings page or the CrossBar Pager to add below a desktop.
- A desktop's number is its position (what the pager tile, its tooltip, the
  settings-page badge and `Window to Desktop N` show). Its name is only a
  label: a new desktop gets the lowest unused `Desktop N`, which can differ
  from its position after an insert or reorder.
- Overview's grid, its desktop drag-to-reorder, and the desktop-switch OSD
  do not know about columns (see
  [docs/RELEASE_CLEANUP.md](docs/RELEASE_CLEANUP.md)).

## After the first release

- A global shortcut that returns every column to its home row (not a pager
  setting; the pager could call the same action).
- The PPA and the update pipeline above.
- Nested-Plasma screenshot CI for the pager and the Slide animation.

## Non-goals

- One AppImage or Flatpak of KWin (wrong layer).
- One artifact for every distro.
- Treating a green run on KDE's `invent` CI as a green distro build.
