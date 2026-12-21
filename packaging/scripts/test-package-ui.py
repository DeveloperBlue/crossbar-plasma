#!/usr/bin/env python3
"""Drive the installed settings page through its accessibility tree (AT-SPI),
against a live CrossBar kwin_wayland, and check both sides agree.

    test-package-ui.py reset               (KWin back to one desktop, no column layout)
    test-package-ui.py apply-layout PID    (build 1-2-2-1 with the page's buttons, press Apply)
    test-package-ui.py add-to-existing PID (then add between existing desktops, press Apply)
    test-package-ui.py follow-external PID (KWin changes under the page; the page follows)
    test-package-ui.py banner PID          (unsaved edit + outside change shows the banner)
    test-package-ui.py matches-kwin PID    (a freshly opened page shows KWin's layout)

PID is a kcmshell6 kcm_kwin_virtualdesktops already running as a Wayland client
of that KWin with QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 (Qt's VNC platform has no
accessibility). Needs python3-gi, gir1.2-atspi-2.0 and at-spi2-core.
Prints PASS/FAIL lines and exits non-zero on failure.
"""
import importlib.util
import os
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib  # noqa: E402

_spec = importlib.util.spec_from_file_location(
    "kwin_dbus", os.path.join(os.path.dirname(os.path.abspath(__file__)), "test-package-dbus.py"))
kwin = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(kwin)
report = kwin.report

BANNER_TEXT = "changed outside this settings application"


def wait_for(predicate, timeout=10.0, interval=0.2):
    """Poll until predicate() is truthy; return its last value."""
    deadline = time.time() + timeout
    while True:
        value = predicate()
        if value or time.time() >= deadline:
            return value
        time.sleep(interval)


# --- accessibility tree -----------------------------------------------------

def find_app(pid):
    def lookup():
        desktop = Atspi.get_desktop(0)
        for i in range(desktop.get_child_count()):
            app = desktop.get_child_at_index(i)
            try:
                if app is not None and app.get_process_id() == pid:
                    return app
            except GLib.Error:
                pass  # an application that just quit
        return None
    app = wait_for(lookup, timeout=30)
    if app is None:
        raise RuntimeError(f"process {pid} never appeared on the accessibility bus")
    return app


def walk(node, seen=None):
    """Every node under this one. Qt on 26.10 lists the page's contents twice (once under
    the application, once under its dialog), so a node seen again with the same role, name
    and position is skipped."""
    seen = set() if seen is None else seen
    box = node.get_extents(Atspi.CoordType.WINDOW)
    key = (node.get_role(), node.get_name(), box.x, box.y, box.width, box.height)
    if key not in seen:
        seen.add(key)
        yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child is not None:
            yield from walk(child, seen)


def has_state(node, state):
    return node.get_state_set().contains(state)


def showing(node):
    return has_state(node, Atspi.StateType.SHOWING)


def center(node):
    box = node.get_extents(Atspi.CoordType.WINDOW)
    return box.x + box.width // 2, box.y + box.height // 2


def buttons(app, name):
    """Showing buttons with this accessible name, left to right."""
    found = [n for n in walk(app)
             if n.get_role() == Atspi.Role.BUTTON and n.get_name() == name and showing(n)]
    return sorted(found, key=center)


def button(app, name):
    found = wait_for(lambda: buttons(app, name))
    if not found:
        raise RuntimeError(f"no showing '{name}' button")
    return found[0]


def press(node, what):
    if not node.do_action(0):
        raise RuntimeError(f"pressing {what} failed")


def apply_enabled(app):
    return has_state(button(app, "Apply"), Atspi.StateType.ENABLED)


def banner_showing(app):
    return any(BANNER_TEXT in (n.get_name() or "") and showing(n) for n in walk(app))


def preview(app):
    """Read the layout preview as (heights, homes) from where the desktop panels sit."""
    return grid_shape([center(n) for n in walk(app)
                       if n.get_role() == Atspi.Role.LABEL and showing(n)
                       and (n.get_name() or "").startswith("Desktop ")])


def grid_shape(panels):
    """(heights, homes) of desktops drawn at these centre points, one per desktop."""
    if not panels:
        return [], []

    # Columns and rows are a panel apart; a few pixels of slack absorbs rounding.
    def bands(values):
        starts = []
        for v in sorted(set(values)):
            if not starts or v - starts[-1] > 8:
                starts.append(v)
        return lambda v: max(i for i, s in enumerate(starts) if v >= s - 8)
    col_of, row_of = bands([x for x, _ in panels]), bands([y for _, y in panels])
    columns = {}
    for x, y in panels:
        columns.setdefault(col_of(x), []).append(row_of(y))
    rows = [sorted(columns[c]) for c in sorted(columns)]
    heights = [len(r) for r in rows]
    # Every column's home sits on the same row; it is the row all columns share.
    spine = max(r[0] for r in rows)
    homes = [spine - r[0] for r in rows]
    return heights, homes


def fmt(heights, homes):
    return f"{'-'.join(map(str, heights)) or 'none'} (homes {','.join(map(str, homes)) or '-'})"


def kwin_layout():
    return list(kwin.prop("columnHeights")), list(kwin.prop("columnHomes"))


def settle(read, expected, timeout=10.0):
    """Poll read() until it returns expected; return the last value read.

    A read that walks the accessibility tree while the app rebuilds it (a layout change
    recreates the pager's cells) can reach a node that was destroyed mid-walk and get
    "No such object path". That means not settled yet; only the last read may raise."""
    deadline = time.time() + timeout
    while True:
        try:
            value = read()
        except GLib.Error:
            if time.time() >= deadline:
                raise
        else:
            if value == expected or time.time() >= deadline:
                return value
        time.sleep(0.2)


def check_page(app, heights, homes, what):
    """The page shows this layout, has nothing unsaved, and no outside-change banner."""
    ok = True
    got = settle(lambda: preview(app), (heights, homes), timeout=5)
    ok &= report(got == (heights, homes),
                 f"{what}: page preview shows {fmt(heights, homes)}; got {fmt(*got)}")
    ok &= report(not banner_showing(app),
                 f"{what}: no 'changed outside this settings application' banner")
    ok &= report(not apply_enabled(app), f"{what}: Apply is disabled (nothing unsaved)")
    return ok


# --- commands ---------------------------------------------------------------

def cmd_reset():
    kwin.set_layout([], [])
    for desktop_id in kwin.desktop_ids()[1:]:
        kwin.call(kwin.VDM_PATH, kwin.VDM_IFACE, "removeDesktop", "(s)", (desktop_id,))
    kwin.call(kwin.VDM_PATH, "org.freedesktop.DBus.Properties", "Set", "(ssv)",
              (kwin.VDM_IFACE, "rows", GLib.Variant("u", 1)))
    return report(kwin.prop("count") == 1 and kwin_layout() == ([], []),
                  "KWin reset to one desktop, no column layout")


def cmd_apply_layout(app):
    heights, homes = kwin.FIXTURE_HEIGHTS, kwin.FIXTURE_HOMES
    got = settle(lambda: preview(app), ([1], [0]))
    if not report(got == ([1], [0]), f"page opens on one desktop; got {fmt(*got)}"):
        return False

    # 1-2-2-1 with homes 0,1,0,0: three more columns, then one desktop above
    # column 1 and one below column 2 (columns count from 0).
    for n in range(2, 5):
        press(button(app, "Add column"), "Add column")
        if not wait_for(lambda: len(buttons(app, "Add above")) == n):
            raise RuntimeError(f"page did not grow to {n} columns")
    press(buttons(app, "Add above")[1], "Add above (column 1)")
    press(buttons(app, "Add below")[2], "Add below (column 2)")
    got = settle(lambda: preview(app), (heights, homes))
    ok = report(got == (heights, homes),
                f"page buttons built {fmt(heights, homes)}; got {fmt(*got)}")
    ok &= report(wait_for(lambda: apply_enabled(app)), "Apply is enabled with unsaved changes")
    if not ok:
        return False

    press(button(app, "Apply"), "Apply")
    got = settle(kwin_layout, (heights, homes))
    ok &= report(got == (heights, homes), f"after Apply, KWin has {fmt(heights, homes)}; got {fmt(*got)}")
    ok &= report(kwin.prop("rows") == 3, f"after Apply, KWin rows is 3; got {kwin.prop('rows')}")
    time.sleep(1)  # let late property-change signals reach the page
    ok &= check_page(app, heights, homes, "after Apply")
    return ok


def kwin_desktops():
    """KWin's desktops as (id, name), in order."""
    return [(entry[1], entry[2]) for entry in sorted(kwin.prop("desktops"), key=lambda e: e[0])]


def cmd_add_to_existing(app):
    """On KWin's applied 1-2-2-1, add below column 0 and above column 2 in one edit.
    Both new desktops land between existing ones, so KWin must insert them in place."""
    before = kwin_desktops()
    heights, homes = [2, 2, 3, 1], [0, 1, 1, 0]
    press(buttons(app, "Add below")[0], "Add below (column 0)")
    press(buttons(app, "Add above")[2], "Add above (column 2)")
    got = settle(lambda: preview(app), (heights, homes))
    ok = report(got == (heights, homes), f"page buttons built {fmt(heights, homes)}; got {fmt(*got)}")
    press(button(app, "Apply"), "Apply")

    got = settle(kwin_layout, (heights, homes))
    ok &= report(got == (heights, homes), f"after Apply, KWin has {fmt(heights, homes)}; got {fmt(*got)}")
    after = kwin_desktops()
    kept = [d for d in after if d[0] in dict(before)]
    ok &= report(kept == before, "existing desktops keep their order and names")
    new = [i for i, d in enumerate(after) if d[0] not in dict(before)]
    ok &= report(new == [1, 4], f"new desktops sit at positions 1 and 4; got {new}")
    names = [name for _, name in after]
    ok &= report(len(set(names)) == len(names), f"no duplicate names: {names}")
    time.sleep(1)  # let late property-change signals reach the page
    ok &= check_page(app, heights, homes, "after Apply")
    return ok


def cmd_follow_external(app):
    heights, homes = [2, 1, 3], [1, 0, 1]
    kwin.set_layout(heights, homes)
    return check_page(app, heights, homes, f"after KWin changed to {fmt(heights, homes)} over D-Bus")


def cmd_banner(app):
    heights, homes = [2, 1], [1, 0]
    press(button(app, "Add column"), "Add column")
    ok = report(wait_for(lambda: apply_enabled(app)), "unsaved edit enables Apply")
    kwin.set_layout(heights, homes)
    ok &= report(wait_for(lambda: banner_showing(app), timeout=5),
                 "outside change during an unsaved edit shows the banner")
    press(button(app, "Reset"), "Reset")
    ok &= report(wait_for(lambda: not banner_showing(app), timeout=5),
                 "Reset clears the banner")
    ok &= check_page(app, heights, homes, "after Reset")
    return ok


def cmd_matches_kwin(app):
    return check_page(app, *kwin_layout(), "freshly opened page")


def main():
    page_commands = {
        "apply-layout": cmd_apply_layout,
        "add-to-existing": cmd_add_to_existing,
        "follow-external": cmd_follow_external,
        "banner": cmd_banner,
        "matches-kwin": cmd_matches_kwin,
    }
    args = sys.argv[1:]
    if args == ["reset"]:
        run = cmd_reset
    elif len(args) == 2 and args[0] in page_commands and args[1].isdigit():
        run = lambda: page_commands[args[0]](find_app(int(args[1])))  # noqa: E731
    else:
        sys.exit(__doc__)
    try:
        ok = run()
    except (GLib.Error, RuntimeError) as error:
        ok = report(False, f"{args[0]}: {error}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
