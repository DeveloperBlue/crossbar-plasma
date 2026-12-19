# Plan: port CrossBar to Kubuntu 26.04 LTS (Plasma 6.6)

Goal: find out what does not rebase cleanly from our `crossbar` branch
(based on KWin 6.7.5) onto upstream KWin `v6.6.7`, then build and test a
package for Kubuntu 26.04 LTS. This is an investigation first. Nothing here
changes `crossbar` or the 26.10 release.

## Background

- Kubuntu 26.04 LTS ships Plasma 6.6 (Qt 6.10, KDE Frameworks 6.24) and is
  supported until April 2029. Plasma 6.6 is also KDE's LTS (Bullet-Proof KDE),
  with fixes planned until about February 2029.
- Our package is a full KWin build, so it must match the installed Plasma
  version. A 6.7 build cannot run on 6.6. We need a separate 6.6 build.
- Upstream tags available locally: `v6.6.5`, `v6.6.6`, `v6.6.7`. Our branch
  point is `ab7df7ccb7`, just before `v6.7.5`.

## What we are porting

13 commits touch KWin source or tests (everything else is packaging, docs, the
pager and CI, which are independent of the KWin version):

| Commit | Change |
|---|---|
| `4a8fc64738` | independent column navigation and Slide remap |
| `71c6cb9340`, `f552c079c6` | D-Bus: `columnRows`, `setColumnRow`, per-output current desktop |
| `eb22f3d771` | irregular column layout (heights, homes) |
| `4c69362e0e`, `7e7cd394ee`, `ac9fc43cdb`, `48b57ba889` | layout builder in the Virtual Desktops settings page |
| `69d378b818`, `7e6366b734`, `149ad5b840`, `0d94a12bd0`, `d9ee47ab41` | autotest and D-Bus checks |

Files: `src/virtualdesktops.cpp/.h`, `src/dbusinterface.cpp/.h`,
`src/org.kde.KWin.VirtualDesktopManager.xml`, `src/plugins/slide/slide.cpp/.h`,
`src/kcms/desktop/desktopsmodel.cpp/.h`, `src/kcms/desktop/ui/main.qml`,
`autotests/integration/*`.

## Expected risk (upstream lines changed between 6.6.7 and 6.7.5)

| File | Upstream churn | Risk |
|---|---|---|
| `slide.cpp/.h` | 347 | high: most likely to conflict |
| `virtualdesktops.cpp/.h` | 445 | high: core of the feature |
| `dbusinterface.cpp` | 117 | medium |
| `desktopsmodel.cpp` | 84 | medium |
| `autotests/integration/CMakeLists.txt` | 40 | low, but the test may use newer test APIs |
| `main.qml` | 18 | low |
| `desktopsmodel.h`, `.xml`, `dbusinterface.h` | about 0 to 3 | low |

Build requirements: 6.6.7 needs Qt 6.10 and Frameworks 6.22, so the minimums
are lower than 6.7.5 (Frameworks 6.26) and the Kubuntu 26.04 versions should
satisfy them. We still have to confirm the 26.04 package set.

## Step 1: dry-run the conflicts (no build)

Use a separate worktree so the dev tree and `crossbar` stay untouched.

```bash
git worktree add ../crossbar-6.6 -b crossbar-6.6-port v6.6.7
cd ../crossbar-6.6
# Cherry-pick the 13 source commits, oldest first
git cherry-pick 4a8fc64738 71c6cb9340 f552c079c6 eb22f3d771 4c69362e0e \
  69d378b818 7e6366b734 149ad5b840 0d94a12bd0 d9ee47ab41 \
  d3c453fb41 7e7cd394ee ac9fc43cdb 48b57ba889
```

`d3c453fb41` is the rename commit, which also touches non-KWin files, so
expect packaging and docs to come across too. If that is noisy, instead apply
the code only:

```bash
git diff v6.7.5 crossbar -- src autotests | git apply --3way
```

For each conflict, record in the table at the bottom:
- the file and hunk;
- whether upstream moved or changed code we depend on, or we hit an API that
  does not exist in 6.6;
- the fix, and roughly how big it was.

Stop here and report if the conflicts are large. The decision point is whether
a maintained 6.6 branch is affordable.

## Step 2: bring over non-KWin files

Cherry-pick or copy the packaging, pager, docs and workflow files from
`crossbar` (they do not depend on the KWin version). Then change what is
version specific:
- `packaging/VERSION` stays the CrossBar version; the KWin version comes from
  `CMakeLists.txt`, so the package name becomes
  `crossbar-plasma_0.1.0+kwin6.6.7-1_ubuntu26.04_amd64.deb` automatically.
- `packaging/scripts/install-build-deps-ubuntu.sh`: it says "Tuned for 26.10".
  Check it against 26.04 package names.
- Both workflows hard-code `ubuntu:26.10` and "Plasma 6.7" in names and cache
  keys.

## Step 3: build on Ubuntu 26.04

Use a container so nothing on this machine changes:

```bash
docker run --rm -it -v "$PWD":/src ubuntu:26.04 bash
cd /src && packaging/scripts/install-build-deps-ubuntu.sh && packaging/scripts/build.sh
```

Record: missing or older dependencies, private Qt headers needed
(`Qt6GuiPrivate`, `Qt6WaylandClientPrivate`), and compile errors from API
differences between 6.6 and 6.7.

## Step 4: run the checks

1. Build the autotest with `-DBUILD_TESTING=ON` and run
   `crossbar_column_layout_test` (same steps as `ci.yml`).
2. Run the D-Bus smoke check, `packaging/scripts/smoke-crossbar-dbus.sh`.
3. Run `packaging/scripts/build-deb.sh` and inspect the package: size should
   be a few MB, with `Depends: kwin-wayland (>= 6.6.7)`.

## Step 5: test on a real 26.04 install

This cannot be done on the 26.10 machine. Use a Kubuntu 26.04 VM or spare
install. Install the package, log in to **Plasma CrossBar (Wayland)**, and run
the visual checklist in `docs/VERIFICATION_PLAN.md`, plus:
- the Virtual Desktops page shows the layout builder, and rename, add, remove
  and Apply work;
- Slide animates left and right across rows, and swipe previews match;
- the pager works and shows "Not a CrossBar session" under the stock session;
- the other System Settings pages still open.

## Step 6: CI and release matrix

If the port is viable:
- Make `ci.yml` and `release-ubuntu.yml` a matrix of
  (Ubuntu 26.04, Plasma 6.6, branch `plasma-6.6`) and
  (Ubuntu 26.10, Plasma 6.7, branch `crossbar`). Keep one release per tag,
  with one `.deb` per row.
- Decide how the two branches stay in sync: develop on `crossbar`, then
  cherry-pick fixes to `plasma-6.6`. Settle this before the first release
  that includes both.
- Update the README: Requirements and install commands list both releases.

## Decision after step 1

| Result | Action |
|---|---|
| clean or a few small conflicts | continue; support 26.04 LTS as the main target |
| large rewrite in `slide.cpp` or `virtualdesktops.cpp` | consider dropping the Slide change on 6.6 (two-axis animation is cosmetic) and keep only the core and settings page |
| 6.6 lacks an API we rely on | list it here, then decide between a compatibility shim and dropping that feature on 6.6 |

## Findings

Outcome: **viable**. Branch `plasma-6.6` (originally `crossbar-6.6`, worktree `../crossbar-6.6`) is
`v6.6.7` plus the 14 source commits, a 6.6 shim commit, and the packaging. Only
KWin 6.6 code and CrossBar's own changes are in it; no 6.7 features came along.

One cause explains almost all the work: KWin 6.7 added **per-output virtual
desktops** (`m_currentDesktops` keyed by `LogicalOutput*`, an `output` argument
on `setCurrent` and `currentChanged`, and a per-screen `SlideEffectScreen`).
KWin 6.6 has a single `m_current` and a single `SlideEffect`. CrossBar only
touched that API lightly, so a shim was enough and nothing had to be dropped.

| File | Conflict? | Cause | Fix and effort |
|---|---|---|---|
| `src/virtualdesktops.cpp` | yes, 1 hunk in `setCurrent` | 6.7 per-output `setCurrent` | call `syncColumnRowFromDesktop()` in 6.6's single-desktop `setCurrent`; `updateLayout` checks `m_current` instead of `m_currentDesktops`. Navigation code is otherwise identical to `crossbar`. Small |
| `src/virtualdesktops.h` | yes, 3 hunks | 6.7 per-output members and `perOutputVirtualDesktopsChanged` signal next to ours | keep 6.6 members, add ours. Trivial |
| `src/dbusinterface.cpp/.h` | no textual conflict, but did not compile | `currentOnOutput` / `setCurrentOnOutput` used `currentDesktop(output)` and `setCurrent(vd, output)` | same D-Bus signature; validate the output name, then read or set the global current desktop (all outputs switch together on 6.6). Small, separate commit |
| `src/plugins/slide/slide.cpp/.h` | yes, 2 hunks | our hunks were in 6.7's `SlideEffectScreen` | move them to 6.6's `SlideEffect`; `effects->currentDesktop(m_screen)` becomes `effects->currentDesktop()`. Small; two-axis remap kept |
| `src/kcms/desktop/desktopsmodel.cpp/.h` | yes, 3 hunks | formatting only: 6.7 reformatted the D-Bus watcher lambda | keep 6.6 layout, insert ours; identical to `crossbar` apart from whitespace. Trivial |
| `src/kcms/desktop/ui/main.qml` | no | | QML loads on 6.6 without errors (`kcmshell6`, headless) |
| `autotests/integration/*` | yes, `CMakeLists.txt` | 6.6 `integrationTest()` has no `PROPERTIES` argument (would be passed as link libraries), and keeps `HAVE_EI_EVENT_SYNC` | keep libei optional, drop `PROPERTIES RUN_SERIAL TRUE`, keep 6.6's `HAVE_EI_EVENT_SYNC`. The test itself needed no change. Trivial |
| build dependencies | n/a | KWin 6.6.7 requires KDecoration3 6.6.7, Ubuntu 26.04 ships 6.6.4 | `PROJECT_DEP_VERSION` set to 6.6.4, the same as Ubuntu's own `relax-plasma-internal-build-deps.patch`. `apt-get build-dep kwin-wayland` works unchanged. No private Qt header problems |

The step 1 fallback `git diff v6.7.5 crossbar` is wrong: `v6.7.5` is not an
ancestor of `crossbar`, so it would also revert upstream 6.7.5 changes. Use
`git diff ab7df7ccb7 crossbar`. Commits that mix source with packaging were
applied source-only (`format-patch -- src autotests`); the rest came over in
one commit in step 2.

### Steps 2 to 4 (in an `ubuntu:26.04` container)

- Archive: KWin `4:6.6.7-0ubuntu0.1`, Qt 6.10.2, Frameworks 6.24, KDecoration3
  6.6.4. `v6.6.7` is the right base.
- Build: clean on the first compile. No warnings in CrossBar files.
- `testCrossbarColumnLayout`: 7 passed, 0 failed.
- Upstream virtual desktop tests: one run reported 5 passed, 1 skipped (X11
  only); which binary that was is not recorded.
- Upstream `testVirtualDesktop` (integration): 120 passed, 11 failed, all in
  `left()`/`right()` from a second row. Expected: CrossBar moves to the target
  column's remembered row, not the same row. Those 11 expectations have since
  been changed to CrossBar's behaviour on `crossbar`, and CI runs both tests;
  bring that change over with the next port.
- `smoke-crossbar-dbus.sh` against the installed package (`kwin_wayland
  --virtual`): OK. The per-output shim returns the global desktop for a known
  output, an empty string for an unknown one, and ignores unknown outputs on set.
- `build-deb.sh`: `crossbar-plasma_0.1.0+kwin6.6.7-1_ubuntu26.04_amd64.deb`,
  4.7 MB, installs with `apt` on a clean 26.04 container.
- Bug found, also on `crossbar`: Ubuntu's kwin has epoch 4, so the old
  `Depends: kwin-wayland (>= 6.6.7)` accepted any Ubuntu kwin, including the
  wrong Plasma series. Both branches now depend on `>= 4:<version>` and
  `<< 4:<next minor>~`.
- Cosmetic, also on `crossbar`: the layout builder logs QML binding loops
  (`main.qml` lines 223 and 375).

### Step 5

Not done: needs a real Kubuntu 26.04 install or VM.

### Step 6

Done on feature branch `crossbar-release-matrix`, merged into `crossbar` by pull request:
`ci.yml` takes the image and ref as inputs and builds and package-tests the
`.deb`, `release-ubuntu.yml` runs CI per row and publishes those tested files
as one release with both packages, and README and BUILDING describe both
releases, the tag scheme and the cherry-pick policy. On `plasma-6.6`,
`ci.yml` defaults to 26.04 and there is no release workflow, so tags there
never publish.

## Assumptions to check

- The Kubuntu 26.04 archive currently carries KWin 6.6.x (6.6.4 at release,
  newer through updates). Pick the tag that matches what is in the archive
  at build time, not always `v6.6.7`. Checked: the archive has 6.6.7.
- Docker or a 26.04 VM is available. Without one, the CI container
  (`ubuntu:26.04`) can run steps 3 and 4 instead. Checked: steps 3 and 4 ran
  in Docker.
