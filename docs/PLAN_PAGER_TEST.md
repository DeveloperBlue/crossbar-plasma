# Plan: pager test in the package test

Goal: prove in CI that the installed CrossBar Pager loads on a panel, shows
KWin's layout, switches desktops when clicked, and that its Add and Remove
menu items reach KWin. This extends the package test
([PLAN_PACKAGE_TEST.md](PLAN_PACKAGE_TEST.md)); it is a new stage after the
settings page stage and uses the same accessibility approach.

Status: implemented on `crossbar` (stage 6 of `test-package.sh`, helper
`test-package-pager.py`). Not yet backported to `plasma-6.6`; the backport
drops the `pager_check menu` line, since the 6.6 pager has no right-click
menu (step 6). The spike ran in `ubuntu:26.10` with
the CI `.deb` from `148e214341` and the new pager QML copied over it. That
KWin predates `addColumn`, `addDesktopAbove` and `addDesktopBelow`, so Add
was only driven up to pressing the item there; Remove went all the way. The
first CI runs with a fresh build are the full proof.

### Spike results

1. **plasmashell starts headless**, with no software-rendering variables. It
   aborts the shell load unless `kactivitymanagerd` already runs; nothing
   activates it on a bare `dbus-daemon`, so the stage starts it first (path
   from its D-Bus `.service` file). With an empty config it loads the default
   layout, which has the stock pager with the same "Desktop N" buttons, so
   the stage removes every panel before adding its own.
2. **The menu can be driven, with two extra pieces.** Nothing in the
   accessibility tree opens a context menu, so the right-click goes through
   KWin's `org_kde_kwin_fake_input`, spoken by a small raw-Wayland client in
   the helper (no extra packages). KWin only offers that protocol to clients
   whose `.desktop` file asks for it, so the test KWin runs with
   `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1`. Qt leaves popup menus out of an
   application's children on the accessibility bus, so the helper does what
   a screen reader does: it listens for the menu's `showing` event and gets
   the menu and its items from there. Pressing an item through the tree
   leaves the menus open, so the helper closes them with Escape.
3. **The panel and the pager appear on the accessibility bus**, the pager as
   "CrossBar Pager" with one button per desktop. Cells in rows a column is
   not showing are clipped but still listed, with their real positions, so
   the layout reads straight from them while every column sits on its home
   row (true after `setColumnLayout`).

Also found:

- **`python3-dasbus` was missing.** The pager's helper script imports
  `dasbus`, which nothing in the `.deb`'s dependency chain installs, so on a
  clean install the pager never read KWin. `python3` and `gdbus` only
  arrived through other packages' Recommends. All three are now in
  `Depends`.
- **The cell tooltip swallows clicks.** Once the hover tooltip shows (after
  400 ms), a click on that cell does nothing; a quick click works. The stage
  turns `showDesktopTooltips` off so its right-clicks land. Not fixed here.

## Why it is still needed

KWin's own side is covered by `testCrossbarColumnLayout` (layout, navigation,
add, remove, the D-Bus round trip) and by the package test's navigation walk.
Nothing covers the pager itself. It calls KWin through `gdbus` command lines
written as strings in `contents/ui/main.qml` (`editLayout`, `activateDesktop`,
`setColumnRow`). A typo in a method name or argument fails silently: the menu
item just does nothing. That is exactly what happened when the pager called
new methods on an old KWin, and no test noticed.

## Prerequisite: make the pager cells accessible

Today each desktop cell is a bare `MouseArea` (`main.qml`, the `page` delegate,
around line 680) with a number `Text` beside it. Neither shows up as a named,
pressable control in the accessibility tree, so a screen reader cannot use the
pager and the test has nothing to press.

Change, in `plasmoids/com.michaelrooplall.crossbar.pager/contents/ui/main.qml`:

1. On the cell's `MouseArea` (or an `Item` wrapping it), set
   `Accessible.role: Accessible.Button`,
   `Accessible.name:` the desktop's name (or `"Desktop N"` when unnamed, the
   same text the tooltip uses), and `Accessible.onPressAction:` the same call
   as `onClicked` (`root.activateDesktop(page.desk)`).
2. Mark the current desktop's cell with `Accessible.checked: page.isCurrent`
   and `Accessible.checkable: true`, so the test can read which cell is
   current without comparing colours.
3. Give empty grid slots (`!page.desk`) no role, so they are not reported as
   desktops. This matters for the 1-2-2-1 layout, which has gaps.
4. Set `Accessible.name` on the pager's root item (for example
   `"CrossBar Pager"`) so the test can find it among the panel's widgets.

This is worth doing on its own as an accessibility fix. Check by hand with
Orca or `accerciser` that each cell reads as "Desktop N, button".

The a11y tree must expose the same names on both branches, so this change goes
to `crossbar` and then `plasma-6.6` together.

## The stage

Runs after the settings page stage, in the same container, against the same
KWin (`--socket wayland-crossbar-test`). New helper: `test-package-pager.py`,
which reuses the AT-SPI and D-Bus helpers from `test-package-ui.py` and
`test-package-dbus.py`.

1. Start `plasmashell` as a Wayland client of the test KWin with
   `QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1`, with a throwaway `HOME` and
   `XDG_CONFIG_HOME` so it starts from an empty config.
2. Create a panel and add the pager through Plasma's scripting interface,
   `org.kde.PlasmaShell.evaluateScript`:
   `var p = new Panel; p.addWidget("com.michaelrooplall.crossbar.pager");`.
   This is the same mechanism Plasma's own default layouts use. Dragging the
   widget out of the explorer through the accessibility tree would be fragile,
   so it stays in the manual test.
3. Checks, each with `PASS`/`FAIL` lines like the other helpers:
   - **Loads:** the pager appears in the tree, the plasmashell log has no QML
     errors from the pager, and it does not show "Not a CrossBar session".
   - **Layout:** with KWin on 1-2-2-1 (homes 0,1,0,0), the pager's cells,
     read from their positions as `test-package-ui.py` reads the settings
     page preview, form 1-2-2-1.
   - **Click switches:** press the cell named for each of A to F in turn; after
     each, `current` over D-Bus is that desktop and that cell is the checked
     one.
   - **Follows KWin:** switch with `slotSwitchDesktopRight()` (as the
     navigation walk does); the checked cell moves to match.
   - **Follows a layout change:** `setColumnLayout` to a different layout
     over D-Bus; the pager redraws to it.
   - **Menu:** Add (New Column, Row Above, Row Below) and Remove change
     KWin's layout as expected. See the open question below.
4. Stop plasmashell. Keep its log in the artifact as `plasmashell.log`.

Fails on purpose when: the pager is missing from the `.deb`, its QML does not
load, a `gdbus` method name is wrong, or the pager shows the wrong layout.

## Open questions, to settle with a short trial first

Answered; see "Spike results" above.

These are unknown until `plasmashell` runs in the container, so do a spike
before writing the helper (about an hour, one throwaway container with the
latest `.deb`, as was done for the settings page).

1. **Does `plasmashell` start headless in the container?** It may need
   software rendering (`QT_QUICK_BACKEND=software`, `LIBGL_ALWAYS_SOFTWARE=1`)
   and extra packages. It already comes with the `.deb`'s `plasma-workspace`
   dependency. If it does not start, the stage cannot exist; the fallback is
   the manual test plus the checks in "What stays manual".
2. **Can the accessibility tree reach the right-click menu?** The menu is
   built from `Plasmoid.contextualActions` and a `PlasmaExtras.Menu` submenu,
   and plasmashell draws it itself. If the tree exposes its items by name, the
   Menu checks are done by pressing them. If not, drop the Menu checks: the
   `gdbus` strings stay checked by hand, and the `.deb` still gets a cheap
   static check (see below).
3. **Does the panel appear to the accessibility bus** with the pager inside
   it, with the `Accessible.name` set above?

## Cheap static check if the menu cannot be driven

Done anyway, against the live KWin rather than the XML: the stage reads the
method names from the installed `main.qml` and checks each against
`gdbus introspect` of the test KWin. It covers `setColumnRow` (scrolling),
which nothing else exercises, and is the only menu-method check on
`plasma-6.6` once backported.

Extract the `gdbus ... -m org.kde.KWin.VirtualDesktopManager.<method>` method
names from `main.qml` and check that each is in
`src/org.kde.KWin.VirtualDesktopManager.xml`. This catches the typo case
without a running panel. About 15 lines of shell in `test-package.sh`.

## Dependencies to declare (do with this work)

The pager runs `/usr/bin/python3` (hard-coded in `poll()`) and `gdbus`
(from `libglib2.0-bin`). The package test installs `python3` itself, so a
missing runtime dependency would be hidden. Check whether `plasma-workspace`
already pulls both in on 26.04 and 26.10 (`apt-cache depends`, or install the
`.deb` alone in a bare container). Declare them in the `.deb`'s `Depends`
(`packaging/scripts/build-deb.sh`) either way, and remove `python3` from the
test script's extra install list so the test proves the declaration.

## What stays manual

| Check | Why CI cannot |
|---|---|
| Dragging the widget from the explorer onto a real panel | Fragile through the accessibility tree; scripted add covers the same widget |
| Per-screen behaviour with two monitors | One virtual output in CI |
| The pager's look: icons, numbers, tooltips, animation | Not asserted in the tree; the settings page screenshot does not cover the pager |

## Steps

1. Spike: start `plasmashell` in a container with the latest `.deb`; add the
   pager with `evaluateScript`; dump the tree. Answer the three questions.
2. Add the accessibility properties to the pager cells; check by hand.
3. Write `test-package-pager.py` and the new stage in `test-package.sh`.
4. Declare `python3` and `gdbus` in the `.deb`; drop the test's own
   `python3` install.
5. Update `docs/BUILDING.md`, `docs/VERIFICATION_PLAN.md` and
   `docs/PLAN_PACKAGE_TEST.md`.
6. Same change on `plasma-6.6`. Run once on both rows in CI.

Cost: about a minute per run, plus whatever `plasmashell` adds to start-up.
