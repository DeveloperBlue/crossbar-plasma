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
- [ ] Push `crossbar` and `plasma-6.6`, run `ci.yml` (workflow_dispatch) on
  both, and confirm the package test passes with the new pager.
- [ ] Reinstall the pager on a live session and check click, scroll, menu.

## Test gaps to consider

- Slide animation remap: no automated check.
- Wrap-around navigation on an irregular column layout (stock tests cover a
  plain grid only).
- Pager: scroll wheel (`setColumnRow`), icons/tooltips/config page, and the
  "Not a CrossBar session" state under stock KWin.
- `crossbar enable` / `disable` / `status` (only `crossbar help` runs).
- Two outputs / per-output desktops (CI has one virtual output).
- Adding a desktop through the Wayland protocol or `createDesktop` dropping
  the column layout (a known limit; untested either way).
