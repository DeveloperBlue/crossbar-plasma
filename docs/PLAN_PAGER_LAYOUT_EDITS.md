# Plan: pager layout edits in KWin

Goal: move the layout editing behind the CrossBar Pager's right-click menu
out of the pager and into KWin. The pager then makes one D-Bus call per menu
item, and KWin keeps the column layout and each column's memory itself.

Status: steps 1–7 are done; the steps under "After" are left.

## Background

Commit `b6c77ec8fa` added the menu:

- Add Virtual Desktop → New Column / Row Above / Row Below
- Remove Virtual Desktop (the desktop the right-clicked column shows)
- Configure Virtual Desktops (opens the settings page)

The edits are done in the pager's Python helper
(`contents/scripts/kwin-desktops.py`). KWin drops the column layout whenever
the desktop count stops matching it, so the helper creates or removes a
desktop, then sends the whole layout again with `setColumnLayout`, then puts
every column back on the desktop it remembered (`setColumnLayout` sends all
columns home). That is three round trips, a moment where the layout is gone,
and a second copy of the settings page's layout arithmetic.

The settings page keeps its own arithmetic: it edits a draft and applies it
on Apply, which is a different job from live edits.

Since `73b51bebb0`, KWin turns a plain grid into columns when it loads, so a
CrossBar session normally always has a column layout.

## KWin

Files: `src/virtualdesktops.cpp/.h`, `src/dbusinterface.cpp/.h`,
`src/org.kde.KWin.VirtualDesktopManager.xml`.

### 1. Add methods

New D-Bus methods on `org.kde.KWin.VirtualDesktopManager`:

| Method | Effect |
|---|---|
| `addColumn()` | New one-desktop column at the right end |
| `addDesktopAbove(s desktopId)` | New desktop at the top of the column holding `desktopId` |
| `addDesktopBelow(s desktopId)` | New desktop at the bottom of the column holding `desktopId` |

- Nothing is inserted between existing desktops.
- The column is named by a desktop id, not an index: the pager's column
  index can be stale, and an id still names the right column after the
  plain-grid conversion below.
- Each call inserts the desktop at the right list position and updates
  heights and homes in one step, so the layout never goes missing.
- Every column keeps the desktop it remembered. Adding above can move the
  shared home row, so remember desktops, not row numbers, and look their rows
  up again afterwards.
- The new desktop gets KWin's default name.
- At the desktop limit the call does nothing.
- **No column layout** (another program added a desktop mid-session, which
  still drops the layout): first pack the plain grid into columns with the
  same rule `load()` uses, then add. Move that packing out of `load()` into
  one private function both use.

### 2. Removing keeps the layout

Change `removeVirtualDesktop` (used by D-Bus `removeDesktop`, the Wayland
desktop protocol and so the stock pager):

- With a column layout: shrink the desktop's column by one, or remove the
  column if the desktop was its only one. Adjust the column's home the way
  the settings page's `removeCell` does: lower it by one when the removed
  desktop was above it, and keep it inside the column.
- Every column keeps the desktop it remembered; a column whose remembered
  desktop was removed falls back as it does today.
- Without a column layout: unchanged stock behaviour.
- The settings page is unaffected. It removes desktops and then sends its own
  layout, which replaces whatever KWin worked out.

### 3. Removing the current desktop stays in its column

When the removed desktop is current on an output, switch that output to the
desktop below it in the same column, or above it if it was the bottom one.
If it was the column's only desktop, keep today's choice (next desktop in
list order). With per-monitor desktops, do this for every output showing it.

### 4. Tests

In `autotests/integration/crossbar_column_layout_test.cpp`, using the 1-2-2-1
fixture:

- `addColumn`: new column on the right; heights and homes; other columns keep
  their remembered desktop.
- `addDesktopAbove` / `addDesktopBelow`: new desktop at the top / bottom of the
  right column; homes adjusted; remembered desktops and the current desktop
  unchanged, also when the shared home row moves.
- Add on a plain grid: converted, then added.
- Remove from a two-desktop column; remove a one-desktop column; remove a
  column's home desktop.
- Remove the current desktop: lands below, or above for a bottom desktop.
- At the desktop limit, add does nothing.
- One D-Bus round trip for each method (Layer B).

## Pager

Files: `plasmoids/com.michaelrooplall.crossbar.pager/`.

5. The menu stays as it is. Each item calls `gdbus` once through the existing
   `writer` source, which polls afterwards:
   `addColumn`, `addDesktopAbove '<id>'`, `addDesktopBelow '<id>'`,
   `removeDesktop '<id>'`. Remove the extra `editor` data source and
   `editLayout`.
6. Restore `contents/scripts/kwin-desktops.py` to its state before
   `b6c77ec8fa` (read-only state dump).
7. Delete `tests/test_kwin_desktops.py` and the "Pager helper tests" step in
   `.github/workflows/ci.yml`.

Dropped from `b6c77ec8fa`: renaming new desktops to a free "Desktop N", and
the helper's last-desktop check (KWin already refuses to remove the last
desktop; the menu still disables Remove when only one is left).

## After

- Build, run `testCrossbarColumnLayout`, and reinstall the pager
  (`install-user.sh`, then restart plasmashell).
- Port these KWin commits and `73b51bebb0` to the `plasma-6.6` branch
  (see `PORT_PLASMA_6_6_LTS.md`).

## Out of scope

- The "return all columns to home row" shortcut: post-release, listed in
  `RELEASES.md`.
- Adding a desktop through `createDesktop` or the Wayland protocol (the stock
  pager, scripts) still drops the layout until the next login or the next add
  from the CrossBar Pager. A plain "create at position N" cannot say which
  column the desktop belongs to. The settings page is not affected: it sends
  its layout right after adding.
