# Testing CrossBar

What CI checks on every run, how, and what still needs a person. Build and
release steps are in [BUILDING.md](BUILDING.md).

Both branches run the same tests: `crossbar` on Ubuntu 26.10 (Plasma 6.7) and
`plasma-6.6` on Ubuntu 26.04 LTS (Plasma 6.6). The release workflow runs both
and publishes the exact `.deb` files the package test installed.

## Fixture: 1-2-2-1

Column heights `1,2,2,1`, homes `0,1,0,0`. Six desktops, A to F:

```text
col:    0    1    2    3
row 0        B
row 1   A    C    D    F
row 2             E
```

Column 1's home is `C` (the lower one), column 2's is `D`. Every layout test
uses it.

## Build job: autotests

| Test | Covers |
|---|---|
| `testCrossbarColumnLayout` | The feature: layout, homes, navigation, coloured windows follow switches, loading and packing a saved layout, add column/above/below, remove (all cases), and the D-Bus round trips. The reference for behaviour. |
| `testVirtualDesktop`, `testVirtualDesktops` | KWin's own virtual desktop tests (plain grid, removal, `Rows`), run against CrossBar. 11 `left()`/`right()` expectations are adjusted: CrossBar lands on the target column's remembered row, not the same row. They are in `testVirtualDesktop` on 6.7 and in `testVirtualDesktops` on 6.6. |

Locally:

```bash
cmake -S . -B build-ic -DBUILD_TESTING=ON
cmake --build build-ic --target testCrossbarColumnLayout testVirtualDesktop testVirtualDesktops
dbus-run-session -- build-ic/bin/testCrossbarColumnLayout
dbus-run-session -- build-ic/bin/testVirtualDesktop
QT_QPA_PLATFORM=offscreen dbus-run-session -- build-ic/bin/testVirtualDesktops
```

## Package test

[`packaging/scripts/test-package.sh`](../packaging/scripts/test-package.sh)
installs the `.deb` in a fresh container of the same Ubuntu release (the
build container has every `-dev` package and would hide missing runtime
dependencies), starts the installed `kwin_wayland --virtual`, and tests that.
It stops at the first failure. Results, logs and a screenshot are in the
`package-test-<row>` artifact; the pass/fail list is in the job summary.

| Stage | Checks |
|---|---|
| 1. Install | `apt` resolves the dependencies; `Depends` pins one Plasma series; the pager's D-Bus QML module (from `plasma-workspace`) is present; the `crossbar` link, session entry, session env script and pager metadata are right |
| 2. Compositor | KWin starts and loads `/opt/crossbar`'s `libkwin`, not the stock one |
| 3. Core features | The fixture walked through KWin's real shortcut slots (`slotSwitchDesktopUp/Down/Left/Right`, run as KWin scripts), 9 steps, expected desktop after each. Then the per-output D-Bus calls |
| 4. Settings page | `kcmshell6` loads CrossBar's page from `/opt/crossbar` with no QML errors; screenshot `kcm-1-2-2-1.png` through Qt's VNC platform plugin |
| 5. Settings page, used like a person | See below |
| 6. Pager on a panel | See below |
| 7. Session launcher | `crossbar-session` writes its per-login override with `/opt/crossbar` paths, starts Plasma with `CROSSBAR_SESSION=1`, and removes the override at exit (Plasma and the D-Bus wrapper are stubbed) |

Stages 5 and 6 drive the real settings page and pager through the
accessibility tree (AT-SPI), the way KDE's own UI tests do, and check the
result on both sides: KWin over D-Bus, and what the widget shows. There is no
mock KWin. Qt's VNC platform has no accessibility, so the page runs as a
Wayland client of the test KWin.

**Stage 5** ([`test-package-ui.py`](../packaging/scripts/test-package-ui.py)):
builds 1-2-2-1 from one desktop with the page's own buttons (Add column, Add
above, Add below) and presses Apply. KWin must then hold 1-2-2-1 with 3 rows,
and the page must still show it, with Apply disabled and no "changed outside
this settings application" banner. Adding below column 0 and above column 2
of that applied layout must give 2-2-3-1 in KWin, with the new desktops in
place and the old ones keeping their order and names. The page must follow a layout change made
over D-Bus, show the banner when such a change lands on an unsaved edit (Reset
clears it), and show KWin's layout when opened fresh. This stage exists because
stage 4 sets layouts over D-Bus and so never used the page's own Apply.

**Stage 6** ([`test-package-pager.py`](../packaging/scripts/test-package-pager.py)):
every KWin method the installed pager calls (`callKWin(...)` in its
`main.qml`) exists on the installed KWin. Then a throwaway `plasmashell` puts the pager alone on a panel
(scripted, as Plasma's default layouts do), and:

- it loads, shows no "Not a CrossBar session", and has one cell per desktop;
- its cells form 1-2-2-1;
- pressing each cell makes that desktop KWin's current one, and the checked
  cell follows switches made inside KWin;
- it redraws when KWin's layout changes;
- its right-click menu items (New Column, Row Above, Row Below, Remove) change
  KWin's layout as expected.

How the pieces work, for anyone changing the helpers:

- `plasmashell` aborts its load unless `kactivitymanagerd` already runs, so the
  stage starts it first. The default layout has the stock pager too, so the
  stage removes every panel before adding its own.
- Nothing in the accessibility tree opens a context menu. The right-click goes
  through KWin's `org_kde_kwin_fake_input` (a small raw-Wayland client in the
  helper); KWin offers it only with `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1`,
  which the test sets. Qt leaves popup menus out of an application's children,
  so the helper listens for the menu's `showing` event, as a screen reader
  does. Pressing an item leaves menus open; the helper closes them with Escape.
- Qt on 26.10 lists the settings page's contents twice in the tree, so the
  helper skips a node seen again with the same role, name and position.
- Earlier stages can leave two desktops with the same name, so the pager
  stage renames them "Desktop N" before looking cells up by name.
- The pager cells are accessible (button role, desktop name, checked when
  current) so the test, and screen readers, can use them.

## What stays manual

Once per Plasma series, on a real Kubuntu install:

| Check | Why CI cannot |
|---|---|
| Login screen lists **Plasma CrossBar (Wayland)** and logs in | needs a display manager and a real session |
| Plasma starts through its systemd service with the override | containers have no systemd user session |
| System Settings shows the CrossBar page | stages 4 and 5 test `kcmshell6`, not System Settings' plugin lookup |
| Pager added by dragging from the widget explorer; "Not a CrossBar session" under stock Plasma | the scripted add covers the same widget; stock KWin is not in the container |
| Two monitors; per-monitor desktops on 6.7 | one virtual output in CI |
| Slide animation, the pager's look (icons, tooltips) | no OpenGL on the virtual backend; not asserted in the tree |

### Local test VM

A Kubuntu 26.04 VM (Plasma 6.6, plain QEMU/KVM) lives outside the repo in
`~/VMs/crossbar-kubuntu-2604/`. Its `vm` script drives it: `vm start`,
`vm ssh CMD`, `vm scp`, `vm shot` (screenshot), `vm key`/`vm type` (typing
into it), `vm snapshot`/`vm restore`; `vm` alone prints the list. Login and
`sudo` user `crossbar`/`crossbar`, SSH on `127.0.0.1:2222`. Install a
`plasma-6.6` `.deb` with `vm scp` and `apt install`, then pick **Plasma
CrossBar (Wayland)** at login.

The VM display has no clipboard sharing and the viewer catches Meta, so the
session has extra shortcuts: Ctrl+Alt+W (Overview), Ctrl+Alt+G (Grid View),
Ctrl+Alt+arrows (switch desktop). It renders with `llvmpipe`, and KWin turns
animations off on software OpenGL, so
`~/.config/environment.d/90-kwin-animations.conf` sets
`KWIN_EFFECTS_FORCE_ANIMATIONS=1` to get Slide back (choppy; judge direction,
not smoothness).

For the navigation walk, build 1-2-2-1 in the settings page (or with
`dbus-send --session --dest=org.kde.KWin --print-reply /VirtualDesktopManager
org.kde.KWin.VirtualDesktopManager.setColumnLayout array:uint32:1,2,2,1
array:uint32:0,1,0,0`, which changes the desktop count), give each desktop a
distinct wallpaper or window, then check: from A, right lands on C; up B, down
C; right D; down E, up D; right F; from D, left returns to the row last used in
column 1.

## What ships and what does not

None of the test code is in the `.deb`:

- `packaging/scripts/build.sh` configures with `-DBUILD_TESTING=OFF`, so no
  autotest is compiled. CI reconfigures the same tree with tests on *after*
  `build-deb.sh` has packaged it.
- `build-deb.sh` copies only the install tree, the `crossbar` and
  `crossbar-session` scripts, the session entry and env script, and the
  pager's `contents/` and `metadata.json`. Nothing else under `packaging/`
  (the package test and its helpers) is installed.
- `trim-prefix.sh` then drops headers, CMake files, settings pages we do not
  change and data stock KWin already installs, and strips debug info.

## Running the package test yourself

It changes system files (dpkg diversions, stubs), so it refuses to run outside
a container unless `CROSSBAR_TEST_DISPOSABLE=1` is set:

```bash
docker run --rm -v "$PWD":/src ubuntu:26.10 \
  /src/packaging/scripts/test-package.sh /src/dist/crossbar-plasma_*.deb /src/package-test-out
```

Use `ubuntu:26.04` with the 26.04 `.deb`. The first full run takes about 7
minutes, most of it installing the package's dependencies.

## Known issues

- The pager's hover tooltip is Plasma's own tooltip window, which opens beside
  the panel instead of over the cell. The old in-panel tooltip swallowed clicks
  once it showed (after 400 ms). The test still turns `showDesktopTooltips`
  off, so tooltips are only checked by hand.
- The settings page logs QML binding loops (`main.qml` lines 223 and 375).
  Cosmetic; the job summary counts them.
