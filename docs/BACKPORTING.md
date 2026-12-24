# Branches, backports and KWin upgrades

How this repo tracks KWin, and the steps for moving CrossBar between KWin
versions. Written to be followed by a person or an agent.

## Model

| Branch | Base | Ubuntu | Role |
|---|---|---|---|
| `crossbar` | upstream tag `v6.7.5` | 26.10 | Development. New work lands here first. Holds the build, publish and CI workflows. |
| `plasma-6.6` | upstream tag `v6.6.7` | 26.04 LTS | LTS backport. Gets finished changes from `crossbar`. |

- Every branch is **one upstream KWin release tag plus the CrossBar commits**
  on top. Nothing else from upstream.
- Branches never merge into each other (that would drag in the other KWin
  version). Changes move by cherry-pick; KWin versions move by rebase.
- LTS branches are named after the Plasma series they target:
  `plasma-<major>.<minor>`. Release tags: `crossbar-X.Y.Z` on `crossbar`,
  `plasma<major>.<minor>/crossbar-X.Y.Z` on an LTS branch (see
  [BUILDING.md](BUILDING.md#cutting-a-release)).
- Upstream is the `upstream` remote (GitHub mirror of `invent.kde.org/plasma/kwin`).
  The clone is shallow; fetch a tag explicitly before using it:
  `git fetch upstream tag v6.6.8 --no-tags`.

Find a branch's base: `git describe --tags --abbrev=0 --match 'v*' <branch>`.
`git diff <base-tag> <branch>` is then exactly the CrossBar change.

## What CrossBar touches

KWin code (needs care on every port):

| File | What |
|---|---|
| `src/virtualdesktops.cpp/.h` | Column layout, per-column memory, navigation, add/remove in columns, load/save |
| `src/dbusinterface.cpp/.h`, `src/org.kde.KWin.VirtualDesktopManager.xml` | D-Bus properties and methods |
| `src/plugins/slide/slide.cpp/.h` | Two-axis switch shown as a horizontal slide |
| `src/kcms/desktop/desktopsmodel.cpp/.h`, `src/kcms/desktop/ui/main.qml` | Layout builder in the settings page |
| `autotests/integration/crossbar_column_layout_test.cpp`, its line in `autotests/integration/CMakeLists.txt` | The feature's autotest |
| `autotests/integration/virtual_desktop_test.cpp` (6.7) / `autotests/test_virtual_desktops.cpp` (6.6) | 11 stock `left()`/`right()` expectations changed to CrossBar behaviour |

Version independent (normally cherry-pick cleanly): `plasmoids/`,
`packaging/`, `docs/`, `README.md`, `RELEASES.md`, `.github/`.

### Must differ per branch

Never copy these from another branch; set them for the branch's KWin/Ubuntu:

- `CMakeLists.txt`: `PROJECT_VERSION` (comes with the upstream tag) and, on
  `plasma-6.6`, `PROJECT_DEP_VERSION` lowered to what Ubuntu ships (6.6.4).
- `.github/workflows/ci.yml`: default `image`, `label`, `cache-key`.
- `.github/workflows/build-ubuntu.yml`: only on `crossbar`; it builds every
  row, using `lts-ref` for the LTS row. `publish-release.yml` sits next to it
  and publishes a successful build run using the `plasma<ver>/crossbar-*` tag
  scheme.
- `packaging/arch/PKGBUILD` (`_kwinver`, branch), the "Tuned for" line in
  `packaging/scripts/install-build-deps-ubuntu.sh`, the branch tables in
  `README.md`, `RELEASES.md` and this file.

## Known KWin differences (6.6 vs 6.7)

Almost every 6.6 conflict comes from one thing: 6.7 added per-output virtual
desktops. On 6.6:

- `virtualdesktops`: a single `m_current`, not `m_currentDesktops` keyed by
  output. Call `syncColumnRowFromDesktop()` in the single-desktop `setCurrent`;
  checks of `m_currentDesktops` become checks of `m_current`.
  `VirtualDesktopGrid` must be `KWIN_EXPORT`ed (the autotest links to it).
- `dbusinterface.cpp`: `currentOnOutput` / `setCurrentOnOutput` keep the same
  D-Bus signature, validate the output name, then read/set the one current
  desktop.
- `slide.cpp/.h`: no `SlideEffectScreen`; the hunks go into `SlideEffect`, and
  `effects->currentDesktop(m_screen)` becomes `effects->currentDesktop()`.
- `autotests/integration/CMakeLists.txt`: `integrationTest()` has no
  `PROPERTIES` argument.
- `desktopsmodel.cpp`: 6.7 reformatted a lambda; conflicts are whitespace only.
- Pager: asks `VirtualDesktopInfo` for the per-screen desktop only when that
  call exists, so the same QML runs on both.

Add a section like this one for each new LTS once its port is done.

## Backport a change (`crossbar` → LTS)

```bash
git switch plasma-6.6
git cherry-pick -x <commit>...          # oldest first
```

- Non-KWin files: take `crossbar`'s version, except the per-branch items above.
- KWin files: resolve with the differences above. Keep the 6.6 code shape;
  only add CrossBar's lines. Do not pull in 6.7 APIs or refactors.
- A commit that mixes source and packaging can be split:
  `git format-patch -1 <commit> -- src autotests` and apply that, then
  cherry-pick the rest with `--no-commit` and drop the source half.
- `git log --format=%s v6.7.5..crossbar` vs `v6.6.7..plasma-6.6` shows what is
  missing (port commits have their own subjects on the LTS branch).

## Move a branch to a new KWin point release (e.g. 6.6.7 → 6.6.8)

```bash
git fetch upstream tag v6.6.8 --no-tags
git rebase --onto v6.6.8 v6.6.7 plasma-6.6
git push --force-with-lease origin plasma-6.6
```

Same for `crossbar` with its 6.7 tags. Check the Ubuntu archive first:
the base tag should match the `kwin` version Ubuntu ships for that release,
because the `.deb` pins `Depends` to it.

## Upgrade `crossbar` to a new Plasma series (e.g. 6.8)

1. If the current series stays supported (an Ubuntu release still ships it),
   keep it: `git branch plasma-6.7 crossbar`, set its `ci.yml` defaults, add
   its row to `build-ubuntu.yml`, push it.
2. `git rebase --onto v6.8.0 v6.7.5 crossbar`. Expect conflicts in the KWin
   files above; upstream churn in `virtualdesktops.cpp` and `slide.cpp` is the
   usual cause. Keep upstream's new code and re-apply CrossBar's intent.
3. Update `ci.yml` defaults and the `crossbar` row in `build-ubuntu.yml`,
   plus the branch tables in the docs.
4. Record new API differences under "Known KWin differences".

## New LTS branch (e.g. a future Plasma LTS)

```bash
git fetch upstream tag v6.N.M --no-tags
git switch -c plasma-6.N v6.N.M
git diff <crossbar-base-tag> crossbar -- src autotests | git apply --3way
# fix conflicts and build errors, commit as "Port to KWin 6.N"
git checkout crossbar -- plasmoids packaging docs README.md RELEASES.md .github/workflows/ci.yml
# then set the per-branch items above, commit
```

Then add the row to `build-ubuntu.yml` on `crossbar` (and its `lts-ref`/tag
scheme in `publish-release.yml`), the CI `pull_request` branch list, and the
branch tables.

## Verify every port

Use CI. It builds the branch in its own Ubuntu container, runs the autotests,
then builds and package-tests the `.deb`. Pushing does **not** start it; run it
by hand after pushing both branches:

```bash
gh workflow run build-ubuntu.yml -R <your-fork> --ref crossbar -f lts-ref=plasma-6.6
```

Pass `-R` explicitly: `gh` defaults to the upstream KDE repo. A build run builds
both rows and publishes nothing. A port is done when both rows pass; the manual
checks in [TESTING.md](TESTING.md) follow once per Plasma series.

Build locally only to debug a failing test
([commands](TESTING.md#build-job-autotests)); it is a full KWin build.

Rebases rewrite history: push with `--force-with-lease`, and never rebase a
release tag (tags stay on the commits that were released).
