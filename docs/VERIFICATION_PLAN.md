# CrossBar verification plan

Build → feature checks → publish. CrossBar Pager and Virtual Desktops KCM
UI are **not** in CI.

## Pipeline

```text
1. Build          compile + DESTDIR install smoke (ci.yml)
2. Feature tests  Layers A+B in CI (same autotest binary)
3. Publish        tag cb-*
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

## Layer C: Visual gate (optional, not CI)

Human checklist only — not required when A+B are green:

```bash
packaging/scripts/verify-crossbar-visual.sh
```

## Notes

- DESTDIR install smoke in `ci.yml` stays separate (packaging layout).
- Pager / KCM UI are out of scope for automated gates.
