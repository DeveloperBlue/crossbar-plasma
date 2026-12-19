#!/usr/bin/env python3
"""D-Bus checks for test-package.sh, run against a live CrossBar kwin_wayland.

    test-package-dbus.py wait
    test-package-dbus.py navigation KWIN_LOG
    test-package-dbus.py per-output OUTPUT_NAME
    test-package-dbus.py set-layout HEIGHTS HOMES      (comma-separated; "" clears)

Needs python3-gi. Prints PASS/FAIL lines and exits non-zero on failure.
"""
import os
import sys
import tempfile
import time

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

SERVICE = "org.kde.KWin"
VDM_PATH = "/VirtualDesktopManager"
VDM_IFACE = "org.kde.KWin.VirtualDesktopManager"

BUS = Gio.bus_get_sync(Gio.BusType.SESSION, None)

# 1-2-2-1 fixture from crossbar_column_layout_test.cpp. Grid:
#   col:   0  1  2  3
#   row 0     B
#   row 1  A  C  D  F
#   row 2        E
FIXTURE_HEIGHTS = [1, 2, 2, 1]
FIXTURE_HOMES = [0, 1, 0, 0]
# (direction, expected desktop letter, reason)
NAVIGATION = [
    ("Up", "A", "nothing above A, no wrap"),
    ("Right", "C", "column 1 starts at its home row"),
    ("Up", "B", ""),
    ("Right", "D", "column 2 still at its home row"),
    ("Down", "E", ""),
    ("Right", "F", ""),
    ("Left", "E", "column 2 remembers row 2"),
    ("Left", "B", "column 1 remembers row 0"),
    ("Left", "A", ""),
]


def call(path, iface, method, signature=None, args=None, reply=None):
    params = GLib.Variant(signature, args) if signature else None
    reply_type = GLib.VariantType.new(reply) if reply else None
    result = BUS.call_sync(SERVICE, path, iface, method, params, reply_type,
                           Gio.DBusCallFlags.NONE, 10000, None)
    return result.unpack() if result is not None else None


def prop(name):
    return call(VDM_PATH, "org.freedesktop.DBus.Properties", "Get", "(ss)",
                (VDM_IFACE, name), "(v)")[0]


def set_current(desktop_id):
    call(VDM_PATH, "org.freedesktop.DBus.Properties", "Set", "(ssv)",
         (VDM_IFACE, "current", GLib.Variant("s", desktop_id)))


def set_layout(heights, homes):
    call(VDM_PATH, VDM_IFACE, "setColumnLayout", "(auau)", (heights, homes))


def desktop_ids():
    return [entry[1] for entry in sorted(prop("desktops"), key=lambda e: e[0])]


def report(ok, what):
    print(f"{'PASS' if ok else 'FAIL'}: {what}", flush=True)
    return ok


def cmd_wait():
    deadline = time.time() + 30
    while time.time() < deadline:
        try:
            prop("count")
            return report(True, "org.kde.KWin VirtualDesktopManager answers on D-Bus")
        except GLib.Error:
            time.sleep(0.5)
    return report(False, "org.kde.KWin VirtualDesktopManager did not appear within 30 s")


def run_kwin_script(source, marker, kwin_log):
    """Load and run a KWin script, then wait for its console.log marker in the kwin log."""
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False) as f:
        f.write(source + f'\nconsole.log("{marker}");\n')
        path = f.name
    name = os.path.basename(path)
    try:
        script_id = call("/Scripting", "org.kde.kwin.Scripting", "loadScript", "(ss)",
                         (path, name), "(i)")[0]
        if script_id < 0:
            raise RuntimeError(f"loadScript returned {script_id}")
        call(f"/Scripting/Script{script_id}", "org.kde.kwin.Script", "run")
        deadline = time.time() + 10
        while time.time() < deadline:
            with open(kwin_log, errors="replace") as log:
                if marker in log.read():
                    return
            time.sleep(0.1)
        raise RuntimeError(f"script marker {marker} never appeared in {kwin_log}")
    finally:
        call("/Scripting", "org.kde.kwin.Scripting", "unloadScript", "(s)", (name,), "(b)")
        os.unlink(path)


def cmd_navigation(kwin_log):
    set_layout(FIXTURE_HEIGHTS, FIXTURE_HOMES)
    ids = desktop_ids()
    if not report(len(ids) == 6, f"fixture has 6 desktops (got {len(ids)})"):
        return False
    letters = dict(zip(ids, "ABCDEF"))
    set_current(ids[0])
    if not report(prop("current") == ids[0], "start on A"):
        return False
    ok = True
    for step, (direction, expect, why) in enumerate(NAVIGATION):
        run_kwin_script(f"workspace.slotSwitchDesktop{direction}();",
                        f"crossbar-nav-{os.getpid()}-{step}", kwin_log)
        got = letters.get(prop("current"), "?")
        note = f" ({why})" if why else ""
        ok &= report(got == expect, f"{direction:<5} -> {expect}{note}; got {got}")
    return ok


def cmd_per_output(output):
    ok = True
    current = prop("current")
    got = call(VDM_PATH, VDM_IFACE, "currentOnOutput", "(s)", (output,), "(s)")[0]
    ok &= report(got == current, f"currentOnOutput({output}) is the current desktop")
    got = call(VDM_PATH, VDM_IFACE, "currentOnOutput", "(s)", ("BOGUS-OUTPUT",), "(s)")[0]
    ok &= report(got == "", "currentOnOutput(unknown output) is empty")

    ids = desktop_ids()
    target = next(i for i in ids if i != current)
    call(VDM_PATH, VDM_IFACE, "setCurrentOnOutput", "(ss)", (target, output))
    ok &= report(prop("current") == target, f"setCurrentOnOutput(<id>, {output}) switches")
    other = next(i for i in ids if i != target)
    call(VDM_PATH, VDM_IFACE, "setCurrentOnOutput", "(ss)", (other, "BOGUS-OUTPUT"))
    ok &= report(prop("current") == target, "setCurrentOnOutput(<id>, unknown output) is ignored")
    return ok


def cmd_set_layout(heights, homes):
    parse = lambda s: [int(x) for x in s.split(",") if x]  # noqa: E731
    set_layout(parse(heights), parse(homes))
    return report(list(prop("columnHeights")) == parse(heights),
                  f"columnHeights is [{heights}]")


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    command, args = sys.argv[1], sys.argv[2:]
    handlers = {
        "wait": cmd_wait,
        "navigation": cmd_navigation,
        "per-output": cmd_per_output,
        "set-layout": cmd_set_layout,
    }
    if command not in handlers:
        sys.exit(__doc__)
    try:
        ok = handlers[command](*args)
    except (GLib.Error, RuntimeError, StopIteration) as error:
        ok = report(False, f"{command}: {error}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
