#!/usr/bin/env python3
"""Drive the installed CrossBar Pager on a plasmashell panel through its accessibility
tree (AT-SPI), against a live CrossBar kwin_wayland, and check both sides agree.

    test-package-pager.py add-panel                (one top panel holding only the pager)
    test-package-pager.py loads PID                (the pager is on the panel and reads KWin)
    test-package-pager.py layout PID               (the cells form KWin's 1-2-2-1 layout)
    test-package-pager.py click PID                (pressing each cell switches to it)
    test-package-pager.py follows-kwin PID KWIN_LOG (a switch inside KWin moves the checked cell)
    test-package-pager.py follows-layout PID       (a layout change over D-Bus redraws the pager)
    test-package-pager.py menu PID                 (Add and Remove in the right-click menu)

PID is a plasmashell already running as a Wayland client of that KWin with
QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1. The menu check right-clicks through KWin's
fake input protocol, so KWin must run with KWIN_WAYLAND_NO_PERMISSION_CHECKS=1.
Needs python3-gi, gir1.2-atspi-2.0 and at-spi2-core.
Prints PASS/FAIL lines and exits non-zero on failure.
"""
import importlib.util
import os
import socket
import struct
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib  # noqa: E402

_spec = importlib.util.spec_from_file_location(
    "kcm_ui", os.path.join(os.path.dirname(os.path.abspath(__file__)), "test-package-ui.py"))
ui = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ui)
kwin, report, fmt, wait_for, settle = ui.kwin, ui.report, ui.fmt, ui.wait_for, ui.settle

PAGER_ID = "com.michaelrooplall.crossbar.pager"
PAGER_NAME = "CrossBar Pager"
NOT_CROSSBAR = "Not a CrossBar session"
WAYLAND_DISPLAY = "wayland-crossbar-test"


# --- the pager in the accessibility tree --------------------------------------

def pager(app):
    found = [n for n in ui.walk(app) if n.get_name() == PAGER_NAME and n.get_role() != Atspi.Role.FRAME]
    return found[0] if found else None


def cells(app):
    """The pager's desktop cells, one node per cell. Names can repeat (the settings page
    can leave two desktops with the same name), so this is a list, not a dict."""
    node = pager(app)
    if node is None:
        return []
    return [n for n in ui.walk(node) if n.get_role() == Atspi.Role.BUTTON]


def cell_names(app):
    return sorted(n.get_name() for n in cells(app))


def cell(app, name):
    return next(n for n in cells(app) if n.get_name() == name)


def checked(app):
    return sorted(n.get_name() for n in cells(app) if ui.has_state(n, Atspi.StateType.CHECKED))


def shape(app):
    return ui.grid_shape([ui.center(n) for n in cells(app)])


def name_desktops():
    """Give the desktops unique default names, "Desktop N" by position. Earlier stages
    add and remove desktops on the settings page, which can leave duplicate names, and the
    checks below find cells by name."""
    for position, desktop_id, _ in sorted(kwin.prop("desktops"), key=lambda d: d[0]):
        kwin.call(kwin.VDM_PATH, kwin.VDM_IFACE, "setDesktopName", "(ss)",
                  (desktop_id, f"Desktop {position + 1}"))


def labels():
    """Cell names KWin's desktops should have, in desktop order: the name, or "Desktop N"."""
    desktops = sorted(kwin.prop("desktops"), key=lambda d: d[0])
    return [(desktop_id, name or f"Desktop {position + 1}") for position, desktop_id, name in desktops]


def label_of(desktop_id):
    return dict(labels())[desktop_id]


def check_shape(app, heights, homes, what):
    got = settle(lambda: shape(app), (heights, homes))
    return report(got == (heights, homes), f"{what}: pager shows {fmt(heights, homes)}; got {fmt(*got)}")


def check_current(app, what):
    """The checked cell is KWin's current desktop, and it is the only one."""
    name_desktops()
    expected = [label_of(kwin.prop("current"))]
    got = settle(lambda: checked(app), expected, timeout=8)
    return report(got == expected, f"{what}: checked cell is {expected[0]}; got {', '.join(got) or 'none'}")


# --- KWin fake input: a pointer to open the right-click menu with ---------------

class FakePointer:
    """A pointer driven through org_kde_kwin_fake_input, spoken on the raw Wayland wire.

    KWin adds the pointer when this connects and removes it on close, so keep one
    open for a whole check: plasmashell needs a moment to pick the new pointer up.
    """
    BUTTONS = {"left": 0x110, "right": 0x111}  # BTN_LEFT, BTN_RIGHT
    KEY_ESC = 1

    def __init__(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], WAYLAND_DISPLAY))
        self.buf = b""
        self.last_id = 1  # wl_display
        registry = self.new_id()
        self.send(1, 1, struct.pack("<I", registry))  # wl_display.get_registry
        offered = {}

        def on_global(obj, opcode, msg):
            if obj == registry and opcode == 0:  # wl_registry.global
                name, length = struct.unpack_from("<II", msg)
                version = struct.unpack_from("<I", msg, 8 + length + (-length % 4))[0]
                offered[msg[8:8 + length - 1].decode()] = (name, version)

        self.roundtrip(on_global)
        if "org_kde_kwin_fake_input" not in offered:
            raise RuntimeError("KWin does not offer org_kde_kwin_fake_input "
                               "(start it with KWIN_WAYLAND_NO_PERMISSION_CHECKS=1)")
        name, version = offered["org_kde_kwin_fake_input"]
        if version < 4:
            raise RuntimeError(f"org_kde_kwin_fake_input version {version} has no absolute motion and keys")
        self.fake = self.new_id()
        self.send(registry, 0, struct.pack("<I", name) + self.string("org_kde_kwin_fake_input")
                  + struct.pack("<II", 4, self.fake))  # wl_registry.bind
        self.send(self.fake, 0, self.string("test-package-pager") + self.string("package test"))  # authenticate
        self.roundtrip()
        time.sleep(1.5)

    def close(self):
        self.sock.close()

    def new_id(self):
        self.last_id += 1
        return self.last_id

    @staticmethod
    def string(text):
        data = text.encode() + b"\0"
        return struct.pack("<I", len(data)) + data + b"\0" * (-len(data) % 4)

    @staticmethod
    def fixed(value):
        return struct.pack("<i", round(value * 256))

    def send(self, obj, opcode, payload=b""):
        self.sock.sendall(struct.pack("<II", obj, (8 + len(payload)) << 16 | opcode) + payload)

    def roundtrip(self, on_event=None):
        done = self.new_id()
        self.send(1, 0, struct.pack("<I", done))  # wl_display.sync
        while True:
            while len(self.buf) >= 8:
                obj, word = struct.unpack_from("<II", self.buf)
                size = word >> 16
                if len(self.buf) < size:
                    break
                msg, self.buf = self.buf[8:size], self.buf[size:]
                if obj == done:
                    return
                if obj == 1 and word & 0xFFFF == 0:  # wl_display.error
                    raise RuntimeError(f"Wayland error: {msg[12:].split(b'\0')[0].decode()}")
                if on_event:
                    on_event(obj, word & 0xFFFF, msg)
            data = self.sock.recv(65536)
            if not data:
                raise RuntimeError("KWin closed the fake input connection")
            self.buf += data

    def move(self, x, y):
        self.send(self.fake, 9, self.fixed(x) + self.fixed(y))  # pointer_motion_absolute
        self.roundtrip()

    def click(self, button):
        for state in (1, 0):
            self.send(self.fake, 2, struct.pack("<II", self.BUTTONS[button], state))  # button
            self.roundtrip()
            time.sleep(0.1)

    def escape(self):
        for state in (1, 0):
            self.send(self.fake, 10, struct.pack("<II", self.KEY_ESC, state))  # keyboard_key
        self.roundtrip()


class Menus:
    """Popup menus plasmashell opens. Qt leaves popups out of the application's
    children on the accessibility bus; they are only announced, as screen readers see them."""

    def __init__(self, pid):
        self.pid = pid
        self.shown = []
        self.listener = Atspi.EventListener.new(self.on_event)
        self.listener.register("object:state-changed:showing")

    def on_event(self, event):
        try:
            if (event.detail1 and event.source.get_role() == Atspi.Role.POPUP_MENU
                    and event.source.get_process_id() == self.pid):
                self.shown.append(event.source)
        except GLib.Error:
            pass  # a menu that already closed

    def pump(self):
        context = GLib.MainContext.default()
        while context.iteration(False):
            pass
        return bool(self.shown)

    def next(self, what):
        if not wait_for(self.pump, timeout=5, interval=0.05):
            raise RuntimeError(f"{what} did not open")
        return self.shown.pop(0)

    def close(self):
        self.listener.deregister("object:state-changed:showing")


def menu_item(menu, name):
    for i in range(menu.get_child_count()):
        item = menu.get_child_at_index(i)
        if item is not None and item.get_name() == name:
            return item
    names = [menu.get_child_at_index(i).get_name() for i in range(menu.get_child_count())]
    raise RuntimeError(f"no '{name}' in the menu ({', '.join(n for n in names if n)})")


# --- commands ---------------------------------------------------------------

def plasma_script(source):
    return kwin.BUS.call_sync("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "evaluateScript",
                              GLib.Variant("(s)", (source,)), GLib.VariantType.new("(s)"),
                              0, 10000, None).unpack()[0]


def cmd_add_panel():
    def ready():
        try:
            return plasma_script("print(panels().length)") != ""
        except GLib.Error:
            return False
    if not report(wait_for(ready, timeout=60, interval=0.5), "plasmashell answers on D-Bus"):
        return False
    # The cell tooltip opens under the pointer and takes the right-click, so it is off.
    out = plasma_script(f"""
        panels().forEach(function (p) {{ p.remove(); }});
        var panel = new Panel;
        panel.location = "top";
        panel.floating = false;
        var pager = panel.addWidget("{PAGER_ID}");
        pager.currentConfigGroup = ["General"];
        pager.writeConfig("showDesktopTooltips", false);
        pager.reloadConfig();
        print(panels().length + " " + panel.widgets().length + " " + pager.type);
    """).strip()
    return report(out == f"1 1 {PAGER_ID}", f"one top panel holding only {PAGER_ID}; got '{out}'")


def cmd_loads(app):
    name_desktops()
    ok = report(wait_for(lambda: pager(app), timeout=30) is not None,
                f"'{PAGER_NAME}' is on the panel in the accessibility tree")
    expected = sorted(name for _, name in labels())
    got = settle(lambda: cell_names(app), expected, timeout=15)
    ok &= report(got == expected, f"pager has a cell per KWin desktop ({len(expected)}); got {len(got)}")
    note = [n for n in ui.walk(app) if n.get_name() == NOT_CROSSBAR and ui.showing(n)]
    ok &= report(not note, f"pager does not show '{NOT_CROSSBAR}'")
    return ok


def cmd_layout(app):
    return check_shape(app, kwin.FIXTURE_HEIGHTS, kwin.FIXTURE_HOMES, "KWin on the fixture")


def cmd_click(app):
    ok = True
    for letter, (desktop_id, name) in zip("ABCDEF", labels()):
        ui.press(cell(app, name), name)
        got = settle(lambda: kwin.prop("current"), desktop_id, timeout=5)
        ok &= report(got == desktop_id, f"pressing '{name}' ({letter}) makes it KWin's current desktop")
        ok &= check_current(app, f"after pressing {letter}")
    return ok


def cmd_follows_kwin(app, kwin_log):
    # A fresh layout puts every column back on its home row, so right of A is C.
    kwin.set_layout(kwin.FIXTURE_HEIGHTS, kwin.FIXTURE_HOMES)
    ids = kwin.desktop_ids()
    kwin.set_current(ids[0])
    ok = check_current(app, "after KWin switched to A")
    kwin.run_kwin_script("workspace.slotSwitchDesktopRight();", f"crossbar-pager-{os.getpid()}", kwin_log)
    ok &= report(kwin.prop("current") == ids[2], "slotSwitchDesktopRight moved KWin from A to C")
    ok &= check_current(app, "after slotSwitchDesktopRight")
    return ok


def cmd_follows_layout(app):
    heights, homes = [2, 1, 3], [1, 0, 1]
    kwin.set_layout(heights, homes)
    ok = check_shape(app, heights, homes, f"after KWin changed to {fmt(heights, homes)} over D-Bus")
    kwin.set_layout(kwin.FIXTURE_HEIGHTS, kwin.FIXTURE_HOMES)
    ok &= check_shape(app, kwin.FIXTURE_HEIGHTS, kwin.FIXTURE_HOMES, "after KWin changed back")
    return ok


def cmd_menu(app, pid):
    kwin.set_layout(kwin.FIXTURE_HEIGHTS, kwin.FIXTURE_HOMES)
    if not check_shape(app, kwin.FIXTURE_HEIGHTS, kwin.FIXTURE_HOMES, "before the menu"):
        return False
    ids = kwin.desktop_ids()
    letters = dict(zip(ids, "ABCDEF"))
    # (menu path, column to right-click, expected heights, homes). The menu acts on the
    # desktop the column shows; Remove takes the column the first step added.
    steps = [
        (["Add Virtual Desktop", "New Column"], 0, [1, 2, 2, 1, 1], [0, 1, 0, 0, 0]),
        (["Add Virtual Desktop", "Row Above"], 0, [2, 2, 2, 1, 1], [1, 1, 0, 0, 0]),
        (["Add Virtual Desktop", "Row Below"], 3, [2, 2, 2, 2, 1], [1, 1, 0, 0, 0]),
        (["Remove Virtual Desktop"], 4, [2, 2, 2, 2], [1, 1, 0, 0]),
    ]
    menus = Menus(pid)
    pointer = FakePointer()
    ok = True
    try:
        for path, column, heights, homes in steps:
            what = " > ".join(path)
            before = kwin.desktop_ids()
            # Each cell spans its column; the shown one is on the panel, so aim at its middle row.
            columns = sorted({ui.center(n)[0] for n in cells(app)})
            x = columns[column]
            y = ui.center(pager(app))[1]
            # Leave the pager first: the column only learns it is hovered when the pointer
            # enters it, and a layout change can rebuild the column under a resting pointer.
            pointer.move(x, y + 300)
            time.sleep(0.3)
            pointer.move(x, y)
            time.sleep(0.3)  # the column's hover handler marks it as the one under the pointer
            pointer.click("right")
            menu = menus.next("the pager's right-click menu")
            for depth, name in enumerate(path):
                item = menu_item(menu, name)
                if not ui.has_state(item, Atspi.StateType.ENABLED):
                    raise RuntimeError(f"'{name}' is disabled")
                ui.press(item, name)
                if depth + 1 < len(path):
                    menu = menus.next(f"the '{name}' submenu")
            # Pressing an item through the tree leaves its menus open; close each level.
            for _ in path:
                pointer.escape()
                time.sleep(0.2)
            got = settle(ui.kwin_layout, (heights, homes))
            ok &= report(got == (heights, homes),
                         f"{what} on column {column}: KWin has {fmt(heights, homes)}; got {fmt(*got)}")
            if path[0] == "Remove Virtual Desktop":
                gone = [letters.get(i, "the new desktop") for i in before if i not in kwin.desktop_ids()]
                ok &= report(len(gone) == 1 and before[-1] not in kwin.desktop_ids(),
                             f"{what} removed the desktop column {column} showed; removed {', '.join(gone) or 'none'}")
            ok &= check_shape(app, heights, homes, f"after {what}")
            if not ok:
                break
    finally:
        pointer.close()
        menus.close()
    return ok


def main():
    commands = {
        "loads": cmd_loads,
        "layout": cmd_layout,
        "click": cmd_click,
        "follows-kwin": cmd_follows_kwin,
        "follows-layout": cmd_follows_layout,
    }
    args = sys.argv[1:]
    if args == ["add-panel"]:
        run = cmd_add_panel
    elif len(args) >= 2 and args[1].isdigit() and (args[0] in commands or args[0] == "menu"):
        pid = int(args[1])
        if args[0] == "menu":
            run = lambda: cmd_menu(ui.find_app(pid), pid)  # noqa: E731
        else:
            run = lambda: commands[args[0]](ui.find_app(pid), *args[2:])  # noqa: E731
    else:
        sys.exit(__doc__)
    try:
        ok = run()
    except (GLib.Error, RuntimeError, KeyError) as error:
        ok = report(False, f"{args[0]}: {error!r}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
