#!/usr/bin/env python3
"""Tests for the pager helper's layout edits against a fake KWin.

FakeKWin follows VirtualDesktopManager in src/virtualdesktops.cpp: a desktop
count that no longer matches the column layout drops the layout, and
setColumnLayout sends every column back to its home row.

Run: python3 -m unittest discover -s plasmoids/com.michaelrooplall.crossbar.pager/tests
"""
import importlib.util
import pathlib
import sys
import types
import unittest

HELPER = pathlib.Path(__file__).resolve().parent.parent / "contents/scripts/kwin-desktops.py"
spec = importlib.util.spec_from_file_location("kwin_desktops", HELPER)
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)

# The helper imports dasbus.typing only to wrap a D-Bus variant.
dasbus = types.ModuleType("dasbus")
dasbus_typing = types.ModuleType("dasbus.typing")
dasbus_typing.Str = str
dasbus_typing.get_variant = lambda _type, value: value
sys.modules.setdefault("dasbus", dasbus)
sys.modules.setdefault("dasbus.typing", dasbus_typing)


class FakeKWin:
    maximum = 25

    def __init__(self, names, heights=(), homes=(), rows=1, current=None):
        self.desktops = [[f"id-{name}", name] for name in names]
        self.heights = list(heights)
        self.homes = list(homes)
        self.rows = rows
        self.column_rows = []
        self.current = current or self.desktops[0][0]
        self.next_id = 0
        self.update_layout()

    # org.freedesktop.DBus.Properties
    def Get(self, _iface, name):
        return {
            "columnRows": list(self.column_rows),
            "current": self.current,
            "count": len(self.desktops),
            "rows": self.rows,
            "columnHeights": list(self.heights),
            "columnHomes": list(self.homes),
            "desktops": [(i, d[0], d[1]) for i, d in enumerate(self.desktops)],
        }[name]

    def Set(self, _iface, name, value):
        assert name == "current"
        self.current = value
        self.sync_current_row()

    # org.kde.KWin.VirtualDesktopManager
    def createDesktop(self, position, name):
        if len(self.desktops) == self.maximum:
            return
        position = max(0, min(position, len(self.desktops)))
        self.next_id += 1
        self.desktops.insert(position, [f"new-{self.next_id}", name or f"Desktop {position + 1}"])
        self.update_layout()

    def removeDesktop(self, desk_id):
        if len(self.desktops) == 1:
            return
        i = self.ids().index(desk_id)
        del self.desktops[i]
        if self.current == desk_id:
            self.current = self.desktops[min(i, len(self.desktops) - 1)][0]
        self.update_layout()

    def setColumnLayout(self, heights, homes):
        heights, homes = list(heights), list(homes)
        if len(heights) != len(homes) or not heights:
            return
        if any(h == 0 or home >= h for h, home in zip(heights, homes)):
            return
        if sum(heights) > self.maximum:
            return
        self.heights, self.homes = heights, homes
        while len(self.desktops) < sum(heights):
            self.next_id += 1
            self.desktops.append([f"new-{self.next_id}", f"Desktop {len(self.desktops) + 1}"])
        del self.desktops[sum(heights):]
        if self.current not in self.ids():
            self.current = self.desktops[-1][0]
        self.update_layout()
        self.column_rows = [max(self.homes)] * len(self.heights)

    def setColumnRow(self, column, row):
        if column < len(self.column_rows) and self.cell(column, row):
            self.column_rows[column] = row

    def setDesktopName(self, desk_id, name):
        self.desktops[self.ids().index(desk_id)][1] = name

    # Layout bookkeeping
    def ids(self):
        return [d[0] for d in self.desktops]

    def update_layout(self):
        if self.heights and sum(self.heights) != len(self.desktops):
            self.heights, self.homes = [], []
        if self.heights:
            self.rows = 1 + max(self.homes) + max(h - 1 - home for h, home in zip(self.heights, self.homes))
        else:
            self.rows = min(self.rows, len(self.desktops))
        desks = [{"position": i, "id": d[0], "name": d[1]} for i, d in enumerate(self.desktops)]
        self.grid, self.rows, columns = helper.build_grid(desks, self.rows, self.heights, self.homes)
        spine = max(self.homes) if self.heights else 0
        self.column_rows = self.column_rows[:columns]
        self.column_rows += [spine] * (columns - len(self.column_rows))
        for x, row in enumerate(self.column_rows):
            if not self.cell(x, row):
                self.column_rows[x] = next(y for y in range(self.rows) if self.cell(x, y))
        self.sync_current_row()

    def cell(self, x, y):
        if 0 <= y < len(self.grid) and 0 <= x < len(self.grid[y]) and self.grid[y][x]:
            return self.grid[y][x]["id"]
        return None

    def coords(self, desk_id):
        for y, row in enumerate(self.grid):
            for x, cell in enumerate(row):
                if cell and cell["id"] == desk_id:
                    return x, y
        raise KeyError(desk_id)

    def sync_current_row(self):
        x, y = self.coords(self.current)
        self.column_rows[x] = y

    def remembered(self):
        return [self.cell(x, y) for x, y in enumerate(self.column_rows)]


def crossbar_1_1_2_2_1(**kwargs):
    """Columns A | B | C1 over C2 (home C2) | D1 over D2 (home D1) | E."""
    kwin = FakeKWin(
        ["A", "B", "C1", "C2", "D1", "D2", "E"],
        heights=[1, 1, 2, 2, 1],
        homes=[0, 0, 1, 0, 0],
        **kwargs,
    )
    kwin.setColumnRow(2, 0)  # column C remembers C1, away from home
    kwin.setColumnRow(3, 2)  # column D remembers D2, away from home
    return kwin


def edit(kwin, command, *args):
    return helper.edit_layout(kwin, kwin, command, list(args))


class EditLayoutTest(unittest.TestCase):
    def test_new_column_goes_to_the_right_end(self):
        kwin = crossbar_1_1_2_2_1()
        before = kwin.remembered()
        edit(kwin, "add-column")
        self.assertEqual(kwin.heights, [1, 1, 2, 2, 1, 1])
        self.assertEqual(kwin.homes, [0, 0, 1, 0, 0, 0])
        self.assertEqual(kwin.desktops[-1][1], "Desktop 8")
        self.assertEqual(kwin.remembered()[:5], before)

    def test_row_above_goes_to_the_top_of_the_column(self):
        kwin = crossbar_1_1_2_2_1(current="id-D2")
        before = kwin.remembered()
        edit(kwin, "add-above", "id-D2")
        self.assertEqual(kwin.heights, [1, 1, 2, 3, 1])
        self.assertEqual(kwin.homes, [0, 0, 1, 1, 0])
        new_id = kwin.ids()[4]
        self.assertTrue(new_id.startswith("new-"))
        self.assertEqual(kwin.ids()[5:7], ["id-D1", "id-D2"])
        self.assertEqual(kwin.remembered(), before)
        self.assertEqual(kwin.current, "id-D2")

    def test_row_below_goes_to_the_bottom_of_the_column(self):
        kwin = crossbar_1_1_2_2_1()
        before = kwin.remembered()
        edit(kwin, "add-below", "id-C1")
        self.assertEqual(kwin.heights, [1, 1, 3, 2, 1])
        self.assertEqual(kwin.homes, [0, 0, 1, 0, 0])
        self.assertEqual(kwin.ids()[2:4], ["id-C1", "id-C2"])
        self.assertTrue(kwin.ids()[4].startswith("new-"))
        self.assertEqual(kwin.remembered(), before)

    def test_new_desktop_gets_a_free_name(self):
        kwin = FakeKWin(["Desktop 1", "Desktop 2", "Desktop 3"], heights=[1, 2], homes=[0, 0])
        edit(kwin, "add-above", "id-Desktop 2")
        # KWin names it after its position, "Desktop 2", which is taken.
        self.assertEqual(kwin.desktops[1][1], "Desktop 4")

    def test_remove_shrinks_the_column(self):
        kwin = crossbar_1_1_2_2_1()
        edit(kwin, "remove", "id-C1")
        self.assertEqual(kwin.heights, [1, 1, 1, 2, 1])
        self.assertEqual(kwin.homes, [0, 0, 0, 0, 0])
        self.assertEqual(kwin.remembered(), ["id-A", "id-B", "id-C2", "id-D2", "id-E"])

    def test_remove_last_desktop_of_a_column_removes_the_column(self):
        kwin = crossbar_1_1_2_2_1()
        edit(kwin, "remove", "id-B")
        self.assertEqual(kwin.heights, [1, 2, 2, 1])
        self.assertEqual(kwin.homes, [0, 1, 0, 0])
        self.assertEqual(kwin.remembered(), ["id-A", "id-C1", "id-D2", "id-E"])

    def test_removing_the_current_desktop_stays_in_its_column(self):
        kwin = crossbar_1_1_2_2_1(current="id-D2")
        edit(kwin, "remove", "id-D2")
        self.assertEqual(kwin.current, "id-D1")
        self.assertEqual(kwin.heights, [1, 1, 2, 1, 1])

    def test_last_desktop_is_kept(self):
        kwin = FakeKWin(["A"], heights=[1], homes=[0])
        with self.assertRaises(helper.LayoutError):
            edit(kwin, "remove", "id-A")
        self.assertEqual(kwin.ids(), ["id-A"])

    def test_plain_grid_is_projected_like_the_settings_page(self):
        kwin = FakeKWin(["1", "2", "3", "4"], rows=2)
        edit(kwin, "add-column")
        self.assertEqual(kwin.heights, [2, 2, 1])
        self.assertEqual(kwin.homes, [0, 0, 0])

    def test_desktop_limit_leaves_the_layout_alone(self):
        names = [str(i) for i in range(FakeKWin.maximum)]
        kwin = FakeKWin(names, heights=[1] * len(names), homes=[0] * len(names))
        with self.assertRaises(helper.LayoutError):
            edit(kwin, "add-below", "id-0")
        self.assertEqual(kwin.heights, [1] * len(names))


if __name__ == "__main__":
    unittest.main()
