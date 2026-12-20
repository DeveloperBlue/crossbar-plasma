# Pre-release cleanup tracker

Tasks from the Dec 2026 cleanup pass. Tick them off as they land on both
branches.

## Tasks

- [x] Measure the diff and dependencies against stock KWin, split by surface
  (feature, pager, tests, other).
- [x] Sort the surfaces into necessary and bloat; remove bloat without losing
  features or breaking users:
  - [x] Pager talks to KWin in-process (`org.kde.plasma.workspace.dbus`)
    instead of spawning a Python helper every 700 ms and `gdbus` per action.
    Drops `python3`, `python3-dasbus`, `libglib2.0-bin` from `Depends`.
  - [x] Drop the redundant `Recommends` (pulled in by `plasma-workspace`) and
    the pre-release `Provides`/`Replaces`/`Conflicts: crossbar-kwin`.
  - [x] Restore stock `autotests/integration/CMakeLists.txt` libei block
    (build deps install `libei-dev`); only the test line stays.
  - [x] Remove dev-era migrations (`independent-columns` drop-ins in
    `bin/crossbar`, legacy pager ids in `install-user.sh`).
  - [x] Remove `smoke-crossbar-dbus.sh` and `verify-crossbar-visual.sh`
    (covered by the autotest and package test; checklist moved to TESTING.md).
- [x] Document how test code stays out of the release build
  (TESTING.md, "What ships and what does not").
- [x] Branches: keep only `crossbar` and `plasma-6.6` (the LTS branch, renamed
  from `crossbar-6.6`); delete merged/stale ones locally and on `origin`;
  fetch only the upstream branches we use.
- [x] Overview of the tests, what they cover and what they miss (TESTING.md
  plus the gaps below).
- [x] Short backport/upgrade guide an agent can follow:
  [BACKPORTING.md](BACKPORTING.md).
- [x] Check `docs/` for missing plans: the six plan docs were folded into
  TESTING.md / BACKPORTING.md; nothing still needed is lost.
- [x] Port this cleanup to `plasma-6.6`.
- [x] Push `crossbar` and `plasma-6.6`, run `ci.yml` (workflow_dispatch) on
  both, and confirm the package test passes with the new pager.
- [ ] Reinstall the pager on a live session and check click, scroll, menu.
- [ ] Settings page: adding above/below an existing column dropped the column
  layout and duplicated a name. Fixed in the page (create at the right
  position, with the right name, one create/remove in flight at a time; a
  removed desktop is no longer reused for an added one) and in KWin
  (`createDesktop` keeps the layout); covered by the autotest and
  package-test stage 5.
- [ ] Same family, fixed in KWin with autotests: `setCount` (Task Manager's
  "New Desktop", `_NET_NUMBER_OF_DESKTOPS`) dropped the layout; windows on a
  removed desktop went to the next desktop in the list, not the one the
  screen moved to in the same column; `setColumnLayout` (every settings-page
  Apply) moved the current desktop's column off the current desktop.

## Known bugs, not yet fixed

- Overview: dragging a desktop to reorder it keeps the column heights and
  reflows the desktops through them, so desktops change columns.
- Overview grid and the desktop-switch OSD draw a plain grid, not the
  columns.
- Per-output desktops share one remembered row per column.
- Settings page with no column layout in KWin (after `rows` is set over
  D-Bus): its column view goes stale after an outside add/remove, and fills
  columns first while KWin fills rows first.
- Settings page lets you add past KWin's maximum of 25; Apply now reports an
  error instead of hanging.
- Setting `rows` over D-Bus clears the layout; scripting's `setRows` does not
  save.

## Test gaps to consider

- Slide animation remap: no automated check.
- Wrap-around navigation on an irregular column layout (stock tests cover a
  plain grid only).
- Pager: scroll wheel (`setColumnRow`), icons/tooltips/config page, and the
  "Not a CrossBar session" state under stock KWin.
- `crossbar enable` / `disable` / `status` (only `crossbar help` runs).
- Two outputs / per-output desktops (CI has one virtual output).
