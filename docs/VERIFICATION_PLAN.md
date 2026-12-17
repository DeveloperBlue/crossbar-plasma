# CrossBar verification plan

Build → feature checks → publish. CrossBar Pager is **not** in CI.

## Pipeline

```text
1. Build          compile + DESTDIR install smoke (ci.yml)
2. Feature tests  Layer A (CI), then B/C before release
3. Publish        tag cb-* / PPA
```

## Fixture: 1-2-2-1

Heights `{1, 2, 2, 1}` · Homes `{0, 1, 0, 0}` · **color each desktop**

```text
col0   col1   col2   col3
 [A]    [B]    [D]    [F]
        [C]*   [E]
```

- `*` = col1 home (lower desk; one above)
- col2 home = `[D]` (upper; one below)
- Colors (wallpaper / solid / labeled window) so switch tests can verify
  by appearance, not only D-Bus id

| Desk | Color   |
|------|---------|
| A    | red     |
| B    | green   |
| C    | blue    |
| D    | cyan    |
| E    | magenta |
| F    | yellow  |

## Layer A — C++ autotests (CI after build)

- Binary: [`autotests/integration/crossbar_column_layout_test.cpp`](../autotests/integration/crossbar_column_layout_test.cpp)
  (`testCrossbarColumnLayout`)
- Apply layout + homes; assert `columnRows` / navigation / colored windows /
  clear layout
- Job in [`.github/workflows/ci.yml`](../.github/workflows/ci.yml): reconfigure
  with `BUILD_TESTING=ON`, build **only** `testCrossbarColumnLayout`, run it
- No pager, no full Plasma session
- Gates PRs / rebase confidence

Local:

```bash
CMAKE_EXTRA_ARGS='-DBUILD_TESTING=ON' packaging/scripts/build.sh
cmake --build build-ic --target testCrossbarColumnLayout -j$(nproc)
dbus-run-session -- build-ic/bin/testCrossbarColumnLayout
```

## Layer B — D-Bus smoke (live session / agent, before publish)

- Script: [`packaging/scripts/smoke-crossbar-dbus.sh`](../packaging/scripts/smoke-crossbar-dbus.sh)
- On running CrossBar: `setColumnLayout` 1-2-2-1 → read back → switch walk
- Restores previous layout unless `KEEP_LAYOUT=1`

```bash
packaging/scripts/smoke-crossbar-dbus.sh
```

## Layer C — Visual gate (human or agent, before `cb-*`)

Checklist script (prints steps):

```bash
packaging/scripts/verify-crossbar-visual.sh
```

1. Apply 1-2-2-1 in Virtual Desktops KCM; colored desktops
2. Walk with keyboard; color matches expected desktop
3. Enter col1 → lower color; col2 → upper color
4. Up from col1 home → upper of col1; down from col2 home → lower of col2
5. Screenshots optional; pager not required

## Notes

- DESTDIR install smoke in `ci.yml` is packaging-only; keep it.
- Full screenshot CI in Actions is a later add-on (nested Plasma is heavy).
- Same fixture is used across A/B/C.
- Also tracked under “feature verification” in `RELEASES.md`.
