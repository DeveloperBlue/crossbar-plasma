# Plan: package test job in CI (install, core features, screenshot)

Goal: every CI run proves that the `.deb` installs on a clean Ubuntu and that
the installed CrossBar works: navigation does what it says, the Virtual
Desktops page loads from CrossBar's install, and the session launcher wires
things up. It also produces a screenshot of the settings page as a build
artifact. No VM, no GPU, no new tooling beyond Ubuntu packages.

This replaces most of the manual check per change. One manual test on a real
Kubuntu install per Plasma series still covers what CI cannot (see the last
table).

## Status

Steps 1 to 3 and 6 are done on `plasma-6.6`:

- `test-package.sh` (with `test-package-dbus.py`) passes every stage in a
  fresh `ubuntu:26.04` container against the 26.04 `.deb`, in about 7 minutes
  including the install.
- Breaking each stage once made that stage fail: `/usr/bin/crossbar` removed
  (stage 1), CrossBar's `libkwin` moved away so the stock one loads (stage 2),
  one navigation expectation changed (stage 3), CrossBar's KCM moved away so
  the stock page loads (stage 4), the override cleanup deleted from
  `crossbar-session` (now stage 7).
- Stage 5 (the page driven through its accessibility tree) was added after
  the first manual test. It fails on the `.deb` from before the page fix.
- The first run caught a real bug: a QML `TypeError` in the settings page when
  a layout change destroyed a desktop tile before its deferred appear check
  ran. Fixed in `main.qml`.
- `ci.yml` has the `.deb` upload and the `package-test` job; `actionlint` and
  `shellcheck` are clean.

The pager stage (now stage 6; the session launcher moved to stage 7) is
described in [PLAN_PAGER_TEST.md](PLAN_PAGER_TEST.md).

Step 4 (the 26.10 run) and step 5 (first GitHub runs) are open.

## What is already proven, and where

These checks all ran by hand during the 6.6 port, in an `ubuntu:26.04`
container. This plan turns them into one script and one CI job.

| Check | Status |
|---|---|
| `.deb` installs with `apt` on a clean 26.04 | done by hand |
| Installed `kwin_wayland --virtual` loads `/opt/crossbar`'s `libkwin` | done by hand (`ldd`) |
| Settings page loads with `kcmshell6`, no QML errors | done by hand |
| Screenshot of the settings page via Qt's VNC platform plugin | done by hand (`vnc-screenshot.py`, committed) |
| Navigation through the real shortcut slots on the installed binary | new |
| Settings page comes from `/opt/crossbar`, not stock KWin | new (by hand it was only inferred from the plugin search order) |
| `crossbar-session` writes and removes its per-login override | new |

## Design

### Where it runs

- `ci.yml`, job `build`: after `build.sh` and before the autotest step
  (which reconfigures with `BUILD_TESTING=ON`), run `build-deb.sh` and upload
  `dist/*.deb` as artifact `ci-deb-<cache-key>`. This costs about
  a minute (install, trim, `dpkg-deb`).
- `ci.yml`, new job `package-test`: `needs: build`, runs in a **fresh**
  container of the same image (`inputs.image`, default per branch). It
  downloads the artifact and runs `packaging/scripts/test-package.sh`. A
  fresh container matters: the build container has every `-dev` package and
  would hide missing runtime dependencies.
- Both branches use the same `ci.yml`, so `crossbar` tests on 26.10 and
  `plasma-6.6` on 26.04. The release workflow calls `ci.yml` per row and
  publishes the `ci-deb-*` files, so a release ships exactly the `.deb` the
  package test installed; it does not build again.

### The script: `packaging/scripts/test-package.sh DEB [OUT_DIR]`

One entry point, so the same thing runs in CI and locally:

```bash
docker run --rm -v "$PWD":/src ubuntu:26.04 \
  /src/packaging/scripts/test-package.sh /src/dist/crossbar-plasma_*.deb /src/package-test-out
```

It runs as root in a disposable container and changes system files there
(stubs, see stage 7). It refuses to run unless `/.dockerenv` exists or
`CROSSBAR_TEST_DISPOSABLE=1` is set, so nobody runs it on a real machine by
accident.

Each stage prints `PASS`/`FAIL` lines; the script exits non-zero on the first
failure. Logs and screenshots go to `OUT_DIR` (default `./package-test-out`).

#### Stage 1: install

1. `apt-get update`, then `apt-get install -y ./crossbar-plasma_*.deb`. Its
   `Depends` must declare the pager's `python3`, `python3-dasbus` and
   `libglib2.0-bin`, and `/usr/bin/python3` must import `dasbus` and `gdbus`
   be on `PATH` before anything else is installed. Then the test tools:
   `kde-cli-tools` (for `kcmshell6`), `dbus`, `python3-gi`, `at-spi2-core` and
   `gir1.2-atspi-2.0` (for stages 5 and 6).
2. `dpkg -s crossbar-plasma` reports `install ok installed`.
3. `Depends` pins the Plasma series: contains `kwin-wayland (>= 4:` and
   `kwin-wayland (<< 4:`.
4. Files exist and point where they should:
   - `/opt/crossbar/bin/kwin_wayland` is executable;
   - `/usr/bin/crossbar` resolves to `/opt/crossbar/bin/crossbar`, and
     `crossbar help` exits 0;
   - `/usr/share/wayland-sessions/plasma-crossbar.desktop` exists, and its
     `Exec=` and `TryExec=` are executable;
   - `/etc/xdg/plasma-workspace/env/crossbar-session.sh` exists;
   - `/usr/share/plasma/plasmoids/com.michaelrooplall.crossbar.pager/metadata.json`
     resolves, and its `Id` is `com.michaelrooplall.crossbar.pager`.

#### Stage 2: start the installed compositor

1. Source `crossbar-session.sh` with `CROSSBAR_SESSION=1` (the same
   environment a CrossBar login gets), create a private `XDG_RUNTIME_DIR`,
   and run everything below inside one `dbus-run-session`.
2. Start `kwin_wayland --virtual --no-lockscreen --width 1280 --height 800`
   and wait (up to 30 s) until `org.kde.KWin` `/VirtualDesktopManager`
   answers.
3. `/proc/<kwin pid>/maps` contains `/opt/crossbar/lib/x86_64-linux-gnu/libkwin.so`
   and no `/usr/lib/x86_64-linux-gnu/libkwin.so`.

#### Stage 3: core features

1. Navigation through the real shortcut code. It first applies the 1-2-2-1
   fixture (heights `1,2,2,1`, homes `0,1,0,0`) and checks it holds 6
   desktops. For each step, write a
   one-line KWin script (`workspace.slotSwitchDesktopRight();` and so on),
   load it with `org.kde.kwin.Scripting.loadScript(path, name)` on
   `/Scripting`, `run()` it on `/Scripting/Script<id>`, unload it, then read
   `current` over D-Bus. These slots are what Ctrl+Meta+arrow calls.

   Desktops A to F are positions 0 to 5 from the `desktops` property. The
   fixture grid is:

   ```
   col:   0  1  2  3
   row 0     B
   row 1  A  C  D  F
   row 2        E
   ```

   Start on A (set `current`), wrapping off, then expect:

   | Step | Expect | Why |
   |---|---|---|
   | Up | A | nothing above A, no wrap |
   | Right | C | column 1 starts at its home row |
   | Up | B | |
   | Right | D | column 2 still at its home row |
   | Down | E | |
   | Right | F | |
   | Left | E | column 2 remembers row 2 |
   | Left | B | column 1 remembers row 0 |
   | Left | A | |

   This is the autotest's fixture, so the two must agree. If the table and
   the autotest ever disagree, the autotest is the reference.
2. Per-output calls: `currentOnOutput("Virtual-0")` equals `current`;
   `currentOnOutput("BOGUS")` is empty; `setCurrentOnOutput(<id>, "Virtual-0")`
   switches; an unknown output does not.

#### Stage 4: settings page and screenshot

1. With the fixture still applied, start
   `QT_QPA_PLATFORM=vnc:size=1100x760,port=5900 kcmshell6 kcm_kwin_virtualdesktops`
   (with a timeout) and wait about 8 s.
2. `/proc/<kcmshell6 pid>/maps` contains
   `/opt/crossbar/.../plasma/kcms/systemsettings/kcm_kwin_virtualdesktops.so`
   and not the stock one under `/usr/lib/x86_64-linux-gnu/qt6/plugins`.
3. `vnc-screenshot.py OUT_DIR/kcm-1-2-2-1.png 5900 3` saves the page.
4. The `kcmshell6` log has no QML errors. Fail on: `TypeError`,
   `ReferenceError`, `is not a type`, `is not installed`,
   `Cannot assign`, `Unable to assign`, `failed to load component`. Binding
   loop warnings are known (`main.qml` lines 223 and 375) and are not
   failures; they are listed in the job summary.
5. Optional sanity check, not a failure: the screenshot is not a single
   colour (catches a page that loaded but drew nothing).

The screenshots are evidence to look at, not pixel comparisons: without
Breeze in the container the page uses Qt's default style, and fonts differ
between images.

#### Stage 5: settings page, used like a person would

Stage 4 sets layouts over D-Bus, so it never exercises the page's own Apply.
The first manual test found two bugs there: the page showed "Virtual desktops
have been changed outside this settings application" right after its own
Apply, and it ignored layout changes made elsewhere. This stage drives the
real page against the real KWin through the accessibility tree (AT-SPI), the
way KDE's own UI tests do. There is no mock.

Qt's VNC platform has no accessibility, so `kcmshell6` runs as a Wayland
client of the test KWin (`--socket wayland-crossbar-test`) with
`QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1`. The accessibility bus starts on demand
from `at-spi2-core`. `test-package-ui.py` finds the page by its pid, presses
buttons by their names (`Add column`, `Add above`, `Add below`, `Apply`,
`Reset`), and reads the preview back from where the `Desktop N` panels sit.

1. `reset`: KWin goes back to one desktop with no column layout.
2. `apply-layout`: on a freshly opened page, three `Add column`, one `Add
   above` on column 1 and one `Add below` on column 2 build 1-2-2-1 (homes
   `0,1,0,0`). Apply is enabled. After Apply, KWin has 1-2-2-1 with 3 rows.
   The page still shows 1-2-2-1, Apply is disabled, and there is no banner.
3. `follow-external`: KWin changes to 2-1-3 over D-Bus. The page shows it,
   with no banner.
4. `banner`: an unsaved edit plus an outside change shows the banner. Reset
   clears it and shows KWin's layout. This also proves the banner check can
   see the banner.
5. `matches-kwin`: a freshly opened page shows KWin's current layout.

The `.deb` from before the fix fails steps 2, 3 and 4.

#### Stage 6: CrossBar Pager on a panel

See [PLAN_PAGER_TEST.md](PLAN_PAGER_TEST.md).

#### Stage 7: session launcher

`crossbar-session` hard-codes `/usr/bin/startplasma-wayland` and
`/usr/lib/x86_64-linux-gnu/libexec/plasma-dbus-run-session-if-needed`. In the
disposable container:

1. Divert both with `dpkg-divert --rename` and put stubs in their place.
   The `plasma-dbus-run-session-if-needed` stub runs its argument. The
   `startplasma-wayland` stub copies
   `$XDG_RUNTIME_DIR/systemd/user/plasma-kwin_wayland.service.d/crossbar-session.conf`
   to `OUT_DIR` and records `CROSSBAR_SESSION` and `CROSSBAR_PREFIX`.
2. Put a `systemctl` stub first on `PATH` that logs its arguments.
3. Run `/opt/crossbar/libexec/crossbar-session`, then check:
   - the copied override sets `PATH`, `LD_LIBRARY_PATH`, `QT_PLUGIN_PATH`,
     `QML_IMPORT_PATH`, `QML2_IMPORT_PATH` and `XDG_DATA_DIRS` to
     `/opt/crossbar` paths that exist;
   - `CROSSBAR_SESSION=1` was set;
   - after it exits, the override file is gone;
   - `systemctl --user daemon-reload` ran before start and after exit.

This does not prove that a real Plasma start picks up the override; that is
the manual test's job.

### Artifacts and job summary

- Upload `OUT_DIR` as artifact `package-test-<cache-key>` (screenshots,
  `kwin` and `kcmshell6` logs, the copied session override), with
  `if: always()` so failures keep their logs.
- Write the stage results and the screenshots' artifact name to
  `$GITHUB_STEP_SUMMARY`. GitHub cannot show artifact images inline in the
  summary, so the summary links the artifact.

### Cost

From the manual runs: installing the `.deb` and its dependencies (Plasma
workspace, KWin) in a fresh container takes about 4 minutes; the stages take
under a minute. So about 5 minutes per row, added after the build.

## Steps

1. Write `test-package.sh` on `plasma-6.6` and run it locally with the
   command above against the 26.04 `.deb` (the `crossbar-2604` container
   and `dist/` already have one). Iterate until every stage passes.
2. Break it on purpose once per stage to see each one fail: install a `.deb`
   with a missing file, swap the navigation table, rename the KCM in
   `/opt`, delete a line from the session override.
3. Add the `build-deb.sh` upload and the `package-test` job to `ci.yml` on
   both branches (same file, different defaults). Lint with `actionlint`.
4. Bring the script to `crossbar` and run it
   against a 26.10 `.deb` in `ubuntu:26.10`.
5. First GitHub runs: open a pull request against each branch. Check the
   timings, the artifacts, and that the screenshot looks right.
6. Update `docs/BUILDING.md` (tests table) and `docs/VERIFICATION_PLAN.md`:
   drop the manual items CI now covers.

## What stays manual (once per Plasma series)

| Check | Why CI cannot |
|---|---|
| Login screen lists **Plasma CrossBar (Wayland)** and logs in | needs a display manager and a real session |
| Plasma starts through its systemd service with the override | containers have no systemd user session |
| System Settings shows the CrossBar page inside a real session | stages 4 and 5 test `kcmshell6`, not System Settings' plugin lookup in a session |
| "Not a CrossBar session" under stock Plasma | needs stock KWin running in the same container |
| Slide animation looks right | KWin's screenshots need OpenGL, which the virtual backend only gets with a DRM device |

## Assumptions to check

- `kcmshell6` is in `kde-cli-tools` on both 26.04 and 26.10. Seen on 26.04.
- Qt's `vnc` platform plugin ships with Qt on both releases. Seen on 26.04
  (`qt6-base`).
- The scripting adaptor on `/Scripting/Script<id>` exposes `run()` under
  `org.kde.kwin.Script` on both 6.6 and 6.7. `/Scripting` with
  `loadScript`/`unloadScript` and the four `slotSwitchDesktop*` slots exist on
  both branches.
- GitHub's container jobs allow `dpkg-divert` and a VNC server on localhost
  inside the container. Both are plain user-space operations.
