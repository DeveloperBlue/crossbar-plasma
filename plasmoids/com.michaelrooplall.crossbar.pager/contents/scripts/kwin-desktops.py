#!/usr/bin/env python3
"""Dump KWin VirtualDesktopManager state as JSON for the plasmoid."""
import json
import os


def unwrap(v):
    return v.unpack() if hasattr(v, "unpack") else v


def build_grid(desktops, rows, column_heights, column_homes):
    """Return row-major grid of desktop dicts or None, matching KWin layout."""
    if column_heights and len(column_heights) == len(column_homes):
        columns = len(column_heights)
        max_home = max(column_homes) if column_homes else 0
        max_below = max(
            (h - 1 - home) for h, home in zip(column_heights, column_homes)
        )
        grid_rows = 1 + max_home + max_below
        spine_y = max_home
        grid = [[None] * columns for _ in range(grid_rows)]
        desk_index = 0
        for x, (height, home) in enumerate(zip(column_heights, column_homes)):
            top = spine_y - home
            for local in range(height):
                if desk_index >= len(desktops):
                    break
                grid[top + local][x] = desktops[desk_index]
                desk_index += 1
        return grid, grid_rows, columns

    # Legacy rectangular: row-major fill
    columns = max(1, (len(desktops) + rows - 1) // rows) if rows else 1
    grid = [[None] * columns for _ in range(rows)]
    desk_index = 0
    for y in range(rows):
        for x in range(columns):
            if desk_index >= len(desktops):
                break
            grid[y][x] = desktops[desk_index]
            desk_index += 1
    return grid, rows, columns


def main() -> int:
    if "DBUS_SESSION_BUS_ADDRESS" not in os.environ:
        os.environ["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path=/run/user/{os.getuid()}/bus"

    from dasbus.connection import SessionMessageBus

    bus = SessionMessageBus()
    props = bus.get_proxy(
        "org.kde.KWin",
        "/VirtualDesktopManager",
        "org.freedesktop.DBus.Properties",
    )
    iface = "org.kde.KWin.VirtualDesktopManager"

    def get(name):
        return unwrap(props.Get(iface, name))

    try:
        column_rows = [int(unwrap(x)) for x in get("columnRows")]
    except Exception:
        # Stock KWin has no columnRows: not a CrossBar compositor.
        print(json.dumps({"crossbar": False}))
        return 0

    current = str(get("current"))
    count = int(unwrap(get("count")))
    rows = int(unwrap(get("rows")))
    try:
        column_heights = [int(unwrap(x)) for x in get("columnHeights")]
        column_homes = [int(unwrap(x)) for x in get("columnHomes")]
    except Exception:
        column_heights = []
        column_homes = []

    desktops = []
    for d in get("desktops"):
        d = unwrap(d)
        desktops.append({
            "position": int(unwrap(d[0])),
            "id": str(unwrap(d[1])),
            "name": str(unwrap(d[2])),
        })

    grid, grid_rows, columns = build_grid(
        desktops, rows, column_heights, column_homes
    )

    print(json.dumps({
        "crossbar": True,
        "current": current,
        "count": count,
        "rows": grid_rows,
        "columns": columns,
        "columnRows": column_rows,
        "columnHeights": column_heights,
        "columnHomes": column_homes,
        "desktops": desktops,
        "grid": grid,
    }))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        raise SystemExit(1)
