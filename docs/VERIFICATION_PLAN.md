# CrossBar verification plan

Build → feature checks → package test → publish. The Virtual Desktops page
is loaded and screenshotted in CI, and the CrossBar Pager runs on a real
plasmashell panel there; the login screen, the pager's look and the Slide
animation are checked by hand once per Plasma series.

## Pipeline

```text
1. Build          compile + DESTDIR install smoke + .deb (ci.yml)
2. Feature tests  Layers A+B in CI (same autotest binary)
3. Package test   Layer P: install the .deb in a fresh container and test it (ci.yml)
4. Publish        tag cb-*
```

## Fixture: 1-2-2-1

Heights `{1, 2, 2, 1}` · Homes `{0, 1, 0, 0}` · **color each desktop**

```text
col0   col1   col2   col3
 [A]    [B]    [D]    [F]
        [C]*   [E]
```

| Desk | Color   |
|------|---------|
| A    | red     |
| B    | green   |
| C    | blue    |
| D    | cyan    |
| E    | magenta |
| F    | yellow  |

## Layer A: C++ autotests (CI)

[`autotests/integration/crossbar_column_layout_test.cpp`](../autotests/integration/crossbar_column_layout_test.cpp)
(`testCrossbarColumnLayout`):

- Apply layout + homes; `columnRows` / navigation / clear
- Colored windows: only the matching desktop’s window is on the current
  desktop after each switch

## Layer B: D-Bus path (CI)

Same binary, `dbusFixtureLayoutAndSwitch`: `setColumnLayout` / property
getters / `current` switches via `org.kde.KWin.VirtualDesktopManager` on
the session bus inside the Wayland test harness.

Optional live-session script (not required for `cb-*`):

```bash
packaging/scripts/smoke-crossbar-dbus.sh
```

## Layer P: Package test (CI)

[`packaging/scripts/test-package.sh`](../packaging/scripts/test-package.sh)
installs the `.deb` from the build job into a fresh container of the same
Ubuntu release, then:

1. Install: `apt` resolves the dependencies; the `Depends` pin, the
   `/usr/bin/crossbar` link, the session entry and the pager metadata are right.
   The pager's runtime (`python3` with `dasbus`, `gdbus`) is declared in
   `Depends` and present before the test installs its own tools.
2. Compositor: the installed `kwin_wayland --virtual` starts and loads
   `/opt/crossbar`'s `libkwin`, not the stock one.
3. Core features: the fixture walked through
   the real shortcut slots (`slotSwitchDesktopUp/Down/Left/Right`, run as KWin
   scripts) with the expected desktop after each step, then the per-output
   D-Bus calls.
4. Settings page: `kcmshell6` loads CrossBar's Virtual Desktops page from
   `/opt/crossbar` with no QML errors; a screenshot with the fixture
   (`kcm-1-2-2-1.png`) through Qt's VNC platform plugin.
5. Settings page, used like a person would: the page runs as a Wayland window
   on the test KWin and
   [`test-package-ui.py`](../packaging/scripts/test-package-ui.py) presses its
   own buttons through the accessibility tree (AT-SPI). It builds 1-2-2-1 from
   one desktop and presses Apply. KWin must then hold 1-2-2-1, and the page
   must still show it, with Apply disabled and no "changed outside this
   settings application" banner. The page also has to follow a layout change
   made over D-Bus, show the banner when that change lands on an unsaved edit,
   and show KWin's layout when opened fresh.
6. CrossBar Pager on a panel: a throwaway `plasmashell` on the test KWin gets
   one panel holding only the pager, added through Plasma's scripting
   interface.
   [`test-package-pager.py`](../packaging/scripts/test-package-pager.py)
   finds its desktop cells in the accessibility tree. The cells must form
   1-2-2-1, pressing each one must switch KWin there, and the checked cell
   must follow switches and layout changes made inside KWin. A right-click
   through KWin's fake input opens the pager's menu: New Column, Row Above,
   Row Below and Remove must each change KWin's layout as expected. No QML
   errors from the pager.
7. Session launcher: `crossbar-session` writes its per-login override with
   `/opt/crossbar` paths, starts Plasma with `CROSSBAR_SESSION=1` and removes
   the override at exit (Plasma and the D-Bus wrapper are stubbed).

Results, logs and screenshots are in the `package-test-<row>` artifact. Design:
[PLAN_PACKAGE_TEST.md](PLAN_PACKAGE_TEST.md).

## Layer C: Visual gate (optional, not CI)

Human checklist only — not required when A, B and P are green:

```bash
packaging/scripts/verify-crossbar-visual.sh
```

## Notes

- DESTDIR install smoke in `ci.yml` stays separate (packaging layout).
- Still manual, once per Plasma series: logging in through the display
  manager, System Settings inside a real session, dragging the pager onto a
  panel from the widget explorer, the pager with two monitors, the pager's
  look (icons, numbers, tooltips, animation), and the Slide animation.
