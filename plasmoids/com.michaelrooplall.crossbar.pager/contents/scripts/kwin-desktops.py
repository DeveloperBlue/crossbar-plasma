#!/usr/bin/env python3
"""Dump KWin VirtualDesktopManager state as JSON for the plasmoid.

With a command, edit the column layout first, then dump the new state:

    kwin-desktops.py add-column
    kwin-desktops.py add-above DESKTOP_ID
    kwin-desktops.py add-below DESKTOP_ID
    kwin-desktops.py remove DESKTOP_ID
"""
import json
import os
import re
import sys

IFACE = "org.kde.KWin.VirtualDesktopManager"


class LayoutError(Exception):
    pass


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


def editable_layout(desktop_count, rows, column_heights, column_homes):
    """Column heights/homes to edit.

    A plain grid has no column layout yet. Project it the way the settings
    page does: desktops in order, packed into columns of `rows`, home on top.
    """
    if column_heights and len(column_heights) == len(column_homes):
        return list(column_heights), list(column_homes)
    rows = max(1, rows)
    heights = []
    remaining = desktop_count
    while remaining > 0:
        heights.append(min(rows, remaining))
        remaining -= heights[-1]
    return heights, [0] * len(heights)


def locate(heights, desk_index):
    """(column, index inside the column) of a desktop list index."""
    start = 0
    for column, height in enumerate(heights):
        if desk_index < start + height:
            return column, desk_index - start
        start += height
    raise LayoutError("desktop is outside the column layout")


def plan_add(heights, homes, where, column):
    """New desktop list position and layout for a desktop added to the layout.

    New columns go to the right end; above/below go to the top/bottom end of
    the column.
    """
    heights, homes = list(heights), list(homes)
    if where == "column":
        heights.append(1)
        homes.append(0)
        return sum(heights) - 1, heights, homes
    start = sum(heights[:column])
    if where == "above":
        position = start
        homes[column] += 1
    else:
        position = start + heights[column]
    heights[column] += 1
    return position, heights, homes


def plan_remove(heights, homes, column, local):
    """Layout after removing one desktop; an emptied column goes away."""
    heights, homes = list(heights), list(homes)
    if heights[column] == 1:
        del heights[column]
        del homes[column]
        return heights, homes
    heights[column] -= 1
    if local < homes[column]:
        homes[column] -= 1
    homes[column] = min(homes[column], heights[column] - 1)
    return heights, homes


def unique_name(name, taken):
    """Renumber "Desktop 3" to the first free "Desktop N" if 3 is taken."""
    if name not in taken:
        return name
    match = re.match(r"^(.*?)(\d+)$", name)
    if not match:
        return name
    prefix = match.group(1)
    number = 1
    while f"{prefix}{number}" in taken:
        number += 1
    return f"{prefix}{number}"


def remembered_desktops(state):
    """Desktop ids each column remembers, so they survive a layout change."""
    grid = state["grid"]
    out = []
    for column, row in enumerate(state["columnRows"]):
        if 0 <= row < len(grid) and 0 <= column < len(grid[row]) and grid[row][column]:
            out.append(grid[row][column]["id"])
    return out


def read_state(props):
    def get(name):
        return unwrap(props.Get(IFACE, name))

    try:
        column_rows = [int(unwrap(x)) for x in get("columnRows")]
    except Exception:
        # Stock KWin has no columnRows: not a CrossBar compositor.
        return {"crossbar": False}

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
    desktops.sort(key=lambda d: d["position"])

    grid, grid_rows, columns = build_grid(
        desktops, rows, column_heights, column_homes
    )

    return {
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
    }


def edit_layout(props, manager, command, args):
    state = read_state(props)
    if not state["crossbar"]:
        raise LayoutError("not a CrossBar session")
    ids = [d["id"] for d in state["desktops"]]
    heights, homes = editable_layout(
        len(ids), state["rows"], state["columnHeights"], state["columnHomes"]
    )
    remembered = remembered_desktops(state)

    def desk_index(desk_id):
        if desk_id not in ids:
            raise LayoutError(f"no desktop {desk_id}")
        return ids.index(desk_id)

    def expect_count(count):
        if int(unwrap(props.Get(IFACE, "count"))) != count:
            raise LayoutError("KWin did not change the desktop count")

    # KWin drops the column layout whenever the desktop count no longer
    # matches it, so every count change is followed by setColumnLayout.
    if command == "add-column":
        _, heights, homes = plan_add(heights, homes, "column", -1)
        manager.setColumnLayout(heights, homes)
        expect_count(len(ids) + 1)
    elif command in ("add-above", "add-below"):
        column, _ = locate(heights, desk_index(args[0]))
        where = "above" if command == "add-above" else "below"
        position, heights, homes = plan_add(heights, homes, where, column)
        manager.createDesktop(position, "")
        expect_count(len(ids) + 1)
        manager.setColumnLayout(heights, homes)
    elif command == "remove":
        if len(ids) <= 1:
            raise LayoutError("cannot remove the last desktop")
        index = desk_index(args[0])
        column, local = locate(heights, index)
        if state["current"] == args[0] and heights[column] > 1:
            from dasbus.typing import Str, get_variant

            # Stay in this column; KWin would pick the next desktop in list
            # order, which for a column's last desktop is the next column.
            neighbour = index + 1 if local + 1 < heights[column] else index - 1
            props.Set(IFACE, "current", get_variant(Str, ids[neighbour]))
        manager.removeDesktop(args[0])
        expect_count(len(ids) - 1)
        heights, homes = plan_remove(heights, homes, column, local)
        manager.setColumnLayout(heights, homes)
    else:
        raise LayoutError(f"unknown command {command}")

    after = read_state(props)
    if after["columnHeights"] != heights or after["columnHomes"] != homes:
        raise LayoutError("KWin rejected the column layout")

    for desk in after["desktops"]:
        if desk["id"] in ids:
            continue
        taken = {d["name"] for d in after["desktops"] if d["id"] != desk["id"]}
        name = unique_name(desk["name"], taken)
        if name != desk["name"]:
            manager.setDesktopName(desk["id"], name)

    # setColumnLayout sends every column back to its home row. Put each column
    # back on the desktop it remembered, and the current desktop's column on it.
    coords = {}
    for y, row in enumerate(after["grid"]):
        for x, cell in enumerate(row):
            if cell:
                coords[cell["id"]] = (x, y)
    wanted = {}
    for desk_id in remembered + [after["current"]]:
        if desk_id in coords:
            x, y = coords[desk_id]
            wanted[x] = y
    for x, y in sorted(wanted.items()):
        if x < len(after["columnRows"]) and after["columnRows"][x] != y:
            manager.setColumnRow(x, y)

    return read_state(props)


def main(argv) -> int:
    if "DBUS_SESSION_BUS_ADDRESS" not in os.environ:
        os.environ["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path=/run/user/{os.getuid()}/bus"

    from dasbus.connection import SessionMessageBus

    bus = SessionMessageBus()
    props = bus.get_proxy(
        "org.kde.KWin",
        "/VirtualDesktopManager",
        "org.freedesktop.DBus.Properties",
    )

    if len(argv) > 1:
        manager = bus.get_proxy("org.kde.KWin", "/VirtualDesktopManager", IFACE)
        state = edit_layout(props, manager, argv[1], argv[2:])
    else:
        state = read_state(props)

    print(json.dumps(state))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        raise SystemExit(1)
