#!/usr/bin/env python3
"""Record a CrossBar demo video of the running session.

Run it in a CrossBar session with the windows you want to show already open on
your desktops. It:

  1. asks the screen-cast portal for a monitor (a dialog on the first run only;
     the choice is remembered),
  2. moves to the first column's home desktop and resets every column to its
     home row,
  3. records while it tours the layout with KWin's own "Switch One Desktop"
     actions, so the slide animation and the pager are exactly what you see:
     right through every column, stepping up or down where a column has more
     than one desktop, then back left so each column shows the row it remembers,
  4. puts your desktops back as they were,
  5. writes demo.mp4 (sized for a GitHub README attachment) and pager.webp (an
     animated close-up of the CrossBar Pager).

The window you start it from is minimized first so it stays out of the video;
--keep-window leaves it alone. --dry-run prints the plan without recording or
switching desktops.

Needs: python3-dbus, python3-gi, gir1.2-gstreamer-1.0, gstreamer1.0-pipewire,
gstreamer1.0-plugins-good, ffmpeg.
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime

try:
    import dbus
    import dbus.service
    from dbus.mainloop.glib import DBusGMainLoop
    import gi
    gi.require_version("Gst", "1.0")
    from gi.repository import GLib, Gst
except (ImportError, ValueError) as error:
    sys.exit(f"error: {error}. Install python3-dbus, python3-gi and gir1.2-gstreamer-1.0.")

KWIN = "org.kde.KWin"
VDM_PATH = "/VirtualDesktopManager"
VDM_IFACE = "org.kde.KWin.VirtualDesktopManager"
PROPS = "org.freedesktop.DBus.Properties"
PORTAL = "org.freedesktop.portal.Desktop"
PORTAL_PATH = "/org/freedesktop/portal/desktop"
SCREENCAST = "org.freedesktop.portal.ScreenCast"
PAGER_ID = "com.michaelrooplall.crossbar.pager"
SHORTCUTS = {
    "left": "Switch One Desktop to the Left",
    "right": "Switch One Desktop to the Right",
    "up": "Switch One Desktop Up",
    "down": "Switch One Desktop Down",
}
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "crossbar-demo")
TOKEN_FILE = os.path.join(CACHE, "restore-token")
GITHUB_VIDEO_LIMIT = 10 * 1024 * 1024
RECEIVER_IFACE = "com.michaelrooplall.CrossbarDemo"


def log(message):
    print(f"==> {message}", flush=True)


# --- KWin --------------------------------------------------------------------

class Desktops:
    """The layout KWin has now, and the state to put back afterwards."""

    def __init__(self, bus):
        self.bus = bus
        try:
            self.heights = [int(h) for h in self.prop("columnHeights")]
        except dbus.DBusException:
            sys.exit("error: KWin has no CrossBar layout. Run this in a Plasma CrossBar session.")
        self.homes = [int(h) for h in self.prop("columnHomes")]
        self.rows = [int(r) for r in self.prop("columnRows")]
        self.current = str(self.prop("current"))
        self.ids = [str(d[1]) for d in sorted(self.prop("desktops"), key=lambda d: int(d[0]))]
        self.spine = max(self.homes)

    def prop(self, name):
        return self.bus.get_object(KWIN, VDM_PATH).Get(VDM_IFACE, name, dbus_interface=PROPS)

    def call(self, method, *args):
        return getattr(self.bus.get_object(KWIN, VDM_PATH), method)(*args, dbus_interface=VDM_IFACE)

    def set_current(self, desktop_id):
        self.bus.get_object(KWIN, VDM_PATH).Set(
            VDM_IFACE, "current", dbus.String(desktop_id, variant_level=1), dbus_interface=PROPS)

    def desktop(self, column, index):
        return self.ids[sum(self.heights[:column]) + index]

    def tour(self):
        """Right through every column, one step up or down where the column has room,
        then back left to the start: each column then shows the row it remembers."""
        steps = []
        for column in range(1, len(self.heights)):
            steps.append("right")
            if self.homes[column] > 0:
                steps.append("up")
            elif self.heights[column] - 1 - self.homes[column] > 0:
                steps.append("down")
        steps += ["left"] * (len(self.heights) - 1)
        if len(self.heights) == 1 and self.heights[0] > 1:
            steps = ["up"] * self.homes[0] + ["down"] * (self.heights[0] - 1)
        return steps

    def go_to_start(self):
        """First column's home desktop, every column on its home row."""
        self.set_current(self.desktop(0, self.homes[0]))
        for column in range(1, len(self.heights)):
            self.call("setColumnRow", dbus.UInt32(column), dbus.UInt32(self.spine))

    def restore(self):
        for column, row in enumerate(self.rows):
            self.call("setColumnRow", dbus.UInt32(column), dbus.UInt32(row))
        self.set_current(self.current)


def invoke(bus, shortcut):
    bus.get_object("org.kde.kglobalaccel", "/component/kwin").invokeShortcut(
        shortcut, dbus_interface="org.kde.kglobalaccel.Component")


# --- where the pager is on screen ---------------------------------------------

class Receiver(dbus.service.Object):
    """Takes the reply of a KWin script, which can only talk back over D-Bus."""

    def __init__(self, bus):
        super().__init__(bus, "/CrossbarDemo")
        self.value = None

    @dbus.service.method(RECEIVER_IFACE, in_signature="s", out_signature="")
    def Report(self, text):
        self.value = str(text)


def dock_windows(bus):
    """Frame geometry of every panel window, in logical pixels."""
    receiver = Receiver(bus)
    source = f"""
const docks = [];
for (const w of workspace.stackingOrder) {{
    if (w.dock) {{
        const g = w.frameGeometry;
        docks.push({{x: g.x, y: g.y, width: g.width, height: g.height}});
    }}
}}
callDBus("{bus.get_unique_name()}", "/CrossbarDemo", "{RECEIVER_IFACE}", "Report", JSON.stringify(docks));
"""
    name = f"crossbar-demo-{os.getpid()}"
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False) as f:
        f.write(source)
        path = f.name
    scripting = bus.get_object(KWIN, "/Scripting")
    try:
        script_id = int(scripting.loadScript(path, name, signature="ss", dbus_interface="org.kde.kwin.Scripting"))
        if script_id < 0:
            raise RuntimeError(f"KWin refused the script ({script_id})")
        bus.get_object(KWIN, f"/Scripting/Script{script_id}").run(dbus_interface="org.kde.kwin.Script")
        context = GLib.MainContext.default()
        deadline = time.time() + 5
        while receiver.value is None and time.time() < deadline:
            context.iteration(False)
            time.sleep(0.02)
    finally:
        scripting.unloadScript(name, dbus_interface="org.kde.kwin.Scripting")
        os.unlink(path)
        receiver.remove_from_connection()
    if receiver.value is None:
        raise RuntimeError("KWin's script never reported the panel windows")
    return json.loads(receiver.value)


def pager_on_screen(bus):
    """(rect, screen) of the first CrossBar Pager on a panel, in logical pixels, or None."""
    script = f"""
for (const p of panels()) {{
    for (const w of p.widgets()) {{
        if (w.type === "{PAGER_ID}") {{
            const s = screenGeometry(p.screen);
            print(JSON.stringify({{location: p.location, thickness: p.height,
                screen: {{x: s.x, y: s.y, width: s.width, height: s.height}}, widget: w.geometry}}) + "\\n");
        }}
    }}
}}
"""
    out = str(bus.get_object("org.kde.plasmashell", "/PlasmaShell").evaluateScript(
        script, dbus_interface="org.kde.PlasmaShell")).strip()
    if not out:
        return None
    info = json.loads(out.splitlines()[0])
    location, thickness, screen, widget = info["location"], info["thickness"], info["screen"], info["widget"]
    horizontal = location in ("top", "bottom")

    def on_edge(d):
        inside = (screen["x"] <= d["x"] and d["x"] + d["width"] <= screen["x"] + screen["width"]
                  and screen["y"] <= d["y"] and d["y"] + d["height"] <= screen["y"] + screen["height"])
        gap = {
            "bottom": screen["y"] + screen["height"] - (d["y"] + d["height"]),
            "top": d["y"] - screen["y"],
            "left": d["x"] - screen["x"],
            "right": screen["x"] + screen["width"] - (d["x"] + d["width"]),
        }.get(location, 1 << 30)
        return inside and gap <= 32 and (d["height"] if horizontal else d["width"]) >= thickness

    docks = [d for d in dock_windows(bus) if on_edge(d)]
    if not docks:
        return None
    dock = docks[0]
    # A floating panel's window has the same margin on every side of its contents.
    margin = ((dock["height"] if horizontal else dock["width"]) - thickness) / 2
    rect = (dock["x"] + margin + widget["x"], dock["y"] + margin + widget["y"], widget["width"], widget["height"])
    return rect, screen


# --- recording ---------------------------------------------------------------

class ScreenCast:
    """A screen-cast portal session for one monitor."""

    def __init__(self, bus):
        self.bus = bus
        self.portal = bus.get_object(PORTAL, PORTAL_PATH)
        self.sender = bus.get_unique_name()[1:].replace(".", "_")
        self.count = 0
        self.session = None

    def request(self, method, *args):
        self.count += 1
        token = f"crossbar_demo_{os.getpid()}_{self.count}"
        path = f"{PORTAL_PATH}/request/{self.sender}/{token}"
        reply = {}
        loop = GLib.MainLoop()

        def on_response(code, results):
            reply.update(code=int(code), results=results)
            loop.quit()

        match = self.bus.add_signal_receiver(on_response, "Response", "org.freedesktop.portal.Request", PORTAL, path)
        options = dbus.Dictionary(dict(args[-1], handle_token=token), signature="sv")
        getattr(self.portal, method)(*args[:-1], options, dbus_interface=SCREENCAST)
        loop.run()
        match.remove()
        if reply["code"] != 0:
            sys.exit(f"error: the screen-cast portal {'was cancelled' if reply['code'] == 1 else 'failed'} ({method})")
        return reply["results"]

    def start(self, cursor):
        results = self.request("CreateSession", {"session_handle_token": f"crossbar_demo_{os.getpid()}"})
        self.session = dbus.ObjectPath(str(results["session_handle"]))
        options = {
            "types": dbus.UInt32(1),  # monitor
            "multiple": False,
            "cursor_mode": dbus.UInt32(2 if cursor else 1),  # embedded or hidden
            "persist_mode": dbus.UInt32(2),  # until revoked
        }
        if os.path.exists(TOKEN_FILE):
            with open(TOKEN_FILE) as f:
                options["restore_token"] = f.read().strip()
        self.request("SelectSources", self.session, options)
        results = self.request("Start", self.session, "", {})
        if "restore_token" in results:
            os.makedirs(CACHE, exist_ok=True)
            with open(TOKEN_FILE, "w") as f:
                f.write(str(results["restore_token"]))
        node, props = results["streams"][0]
        fd = self.portal.OpenPipeWireRemote(self.session, dbus.Dictionary({}, signature="sv"),
                                            dbus_interface=SCREENCAST)
        props = {str(k): tuple(int(v) for v in val) for k, val in props.items() if str(k) in ("position", "size")}
        return int(node), props, fd.take()

    def close(self):
        if self.session:
            self.bus.get_object(PORTAL, self.session).Close(dbus_interface="org.freedesktop.portal.Session")
            self.session = None


class Recorder:
    """PipeWire stream -> GStreamer (constant frame rate, raw YUV) -> ffmpeg (near-lossless H.264)."""

    def __init__(self, fd, node, fps, path):
        read_end, self.write_end = os.pipe()
        self.ffmpeg = subprocess.Popen(
            ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "yuv4mpegpipe", "-i", "pipe:0",
             "-c:v", "libx264", "-preset", "ultrafast", "-crf", "10", path],
            stdin=read_end)
        os.close(read_end)
        self.pipeline = Gst.parse_launch(
            f"pipewiresrc fd={fd} path={node} do-timestamp=true keepalive-time=1000 "
            f"! queue ! videoconvert n-threads=4 ! video/x-raw,format=I420 "
            f"! videorate ! video/x-raw,framerate={fps}/1 "
            f"! y4menc ! fdsink name=sink fd={self.write_end} sync=false")
        self.frames = 0
        pad = self.pipeline.get_by_name("sink").get_static_pad("sink")
        pad.add_probe(Gst.PadProbeType.BUFFER, self._count)

    def _count(self, pad, info):
        self.frames += 1
        return Gst.PadProbeReturn.OK

    def check(self):
        message = self.pipeline.get_bus().pop_filtered(Gst.MessageType.ERROR)
        if message:
            error, debug = message.parse_error()
            raise RuntimeError(f"recording failed: {error.message} ({debug})")

    def start(self):
        self.pipeline.set_state(Gst.State.PLAYING)
        deadline = time.time() + 10
        while self.frames == 0:
            self.check()
            if time.time() > deadline:
                raise RuntimeError("no frames arrived from the screen cast")
            time.sleep(0.05)

    def stop(self):
        self.pipeline.send_event(Gst.Event.new_eos())
        self.pipeline.get_bus().timed_pop_filtered(10 * Gst.SECOND, Gst.MessageType.EOS | Gst.MessageType.ERROR)
        self.pipeline.set_state(Gst.State.NULL)
        os.close(self.write_end)
        if self.ffmpeg.wait() != 0:
            raise RuntimeError("ffmpeg could not write the raw recording")


# --- encoding ----------------------------------------------------------------

def frame_size(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                          "stream=width,height", "-of", "csv=p=0", path],
                         check=True, capture_output=True, text=True).stdout
    width, height = out.strip().split(",")[:2]
    return int(width), int(height)


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args], check=True)


def encode_demo(raw, path, width, skip):
    crf = 23
    while True:
        ffmpeg("-ss", f"{skip}", "-i", raw, "-vf", f"scale='min({width},iw)':-2:flags=lanczos",
               "-c:v", "libx264", "-preset", "slow", "-crf", str(crf), "-pix_fmt", "yuv420p",
               "-movflags", "+faststart", "-an", path)
        if os.path.getsize(path) <= GITHUB_VIDEO_LIMIT or crf >= 35:
            return crf
        crf += 3


def encode_pager(raw, path, crop, skip):
    x, y, w, h = crop
    ffmpeg("-ss", f"{skip}", "-i", raw, "-vf", f"crop={w}:{h}:{x}:{y},fps=30",
           "-c:v", "libwebp_anim", "-quality", "85", "-loop", "0", "-an", path)


def pager_crop(rect, stream, frame, pad):
    """The pager's rectangle in recorded pixels, with some room around it."""
    (px, py), (sw, _) = stream["position"], stream["size"]
    scale = frame[0] / sw
    x0 = max(0, int((rect[0] - pad - px) * scale))
    y0 = max(0, int((rect[1] - pad - py) * scale))
    x1 = min(frame[0], int((rect[0] + rect[2] + pad - px) * scale + 0.5))
    y1 = min(frame[1], int((rect[1] + rect[3] + pad - py) * scale + 0.5))
    return x0, y0, (x1 - x0) // 2 * 2, (y1 - y0) // 2 * 2


def human(size):
    return f"{size / 1024 / 1024:.1f} MB" if size >= 1024 * 1024 else f"{size / 1024:.0f} KB"


# --- main --------------------------------------------------------------------

def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--out", help="output folder (default: ~/Videos/crossbar-demo-<time>)")
    p.add_argument("--steps", help="your own tour instead of the automatic one, e.g. right,up,right,left,left "
                                   "(left/right/up/down, or 'pause' for one extra beat)")
    p.add_argument("--pause", type=float, default=1.4, help="seconds on each desktop (default 1.4)")
    p.add_argument("--lead", type=float, default=1.5, help="seconds before the first switch (default 1.5)")
    p.add_argument("--tail", type=float, default=1.5, help="seconds after the last switch (default 1.5)")
    p.add_argument("--fps", type=int, default=60, help="recording frame rate (default 60)")
    p.add_argument("--width", type=int, default=1280, help="demo.mp4 width in pixels (default 1280)")
    p.add_argument("--cursor", action="store_true", help="show the mouse pointer in the video")
    p.add_argument("--no-pager", action="store_true", help="skip pager.webp")
    p.add_argument("--pager-rect", help="pager position as X,Y,W,H in logical pixels, if it is found wrong")
    p.add_argument("--keep-window", action="store_true", help="do not minimize the window this runs from")
    p.add_argument("--forget-screen", action="store_true", help="ask again which monitor to record")
    p.add_argument("--dry-run", action="store_true", help="print the plan; do not record or switch desktops")
    args = p.parse_args()

    for tool in ("ffmpeg", "ffprobe"):
        if not shutil.which(tool):
            sys.exit(f"error: {tool} not found. Install ffmpeg.")
    Gst.init(None)
    for element in ("pipewiresrc", "y4menc", "videorate", "videoconvert"):
        if not Gst.ElementFactory.find(element):
            sys.exit(f"error: GStreamer element {element} is missing. "
                     "Install gstreamer1.0-pipewire and gstreamer1.0-plugins-good.")

    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    desktops = Desktops(bus)
    steps = args.steps.split(",") if args.steps else desktops.tour()
    unknown = [s for s in steps if s not in SHORTCUTS and s != "pause"]
    if unknown or not steps:
        sys.exit(f"error: bad steps {unknown or '(none)'}; use left, right, up, down or pause")

    pager = None
    if not args.no_pager:
        if args.pager_rect:
            pager = (tuple(float(v) for v in args.pager_rect.split(",")), None)
        else:
            try:
                pager = pager_on_screen(bus)
            except (dbus.DBusException, RuntimeError, ValueError, KeyError) as error:
                print(f"warning: could not find the pager ({error}); skipping pager.webp", file=sys.stderr)
            if pager is None:
                print("warning: no CrossBar Pager on a panel; skipping pager.webp", file=sys.stderr)

    length = args.lead + args.tail + len(steps) * args.pause
    log(f"layout {'-'.join(map(str, desktops.heights))} (home rows {','.join(map(str, desktops.homes))})")
    log(f"tour: {', '.join(steps)} (about {length:.0f} s)")
    if pager:
        log("pager at x={:.0f} y={:.0f} {:.0f}x{:.0f} (logical pixels)".format(*pager[0]))
    if args.dry_run:
        return

    out = args.out or os.path.expanduser(f"~/Videos/crossbar-demo-{datetime.now():%Y%m%d-%H%M%S}")
    os.makedirs(out, exist_ok=True)
    raw = os.path.join(out, "raw.mkv")
    if args.forget_screen and os.path.exists(TOKEN_FILE):
        os.unlink(TOKEN_FILE)

    cast = ScreenCast(bus)
    log("starting the screen cast (pick the monitor with your panel if asked)")
    node, stream, fd = cast.start(args.cursor)
    recorder = None
    moved = False
    try:
        try:
            bus.get_object("org.freedesktop.Notifications", "/org/freedesktop/Notifications").Inhibit(
                "", "Recording a CrossBar demo", dbus.Dictionary({}, signature="sv"),
                dbus_interface="org.freedesktop.Notifications")
        except dbus.DBusException:
            pass  # notifications may show up in the video
        if not args.keep_window:
            invoke(bus, "Window Minimize")
        desktops.go_to_start()
        moved = True
        time.sleep(1.0)  # let the switch to the start finish before recording

        recorder = Recorder(fd, node, args.fps, raw)
        log("recording")
        recorder.start()
        time.sleep(args.lead)
        for step in steps:
            if step != "pause":
                invoke(bus, SHORTCUTS[step])
            time.sleep(args.pause)
            recorder.check()
        time.sleep(args.tail)
        recorder.stop()
        recorder = None
    finally:
        if recorder:
            recorder.pipeline.set_state(Gst.State.NULL)
        if moved:
            desktops.restore()
        cast.close()

    skip = 0.3  # the stream's first frames can be stale
    frame = frame_size(raw)
    demo = os.path.join(out, "demo.mp4")
    log(f"encoding demo.mp4 from a {frame[0]}x{frame[1]} recording")
    crf = encode_demo(raw, demo, args.width, skip)
    results = [(demo, f"H.264, crf {crf}")]

    if pager:
        rect, screen = pager
        if "position" not in stream or "size" not in stream:
            if screen is None:
                screen = {"x": 0, "y": 0, "width": frame[0], "height": frame[1]}
            stream = {"position": (screen["x"], screen["y"]), "size": (screen["width"], screen["height"])}
        crop = pager_crop(rect, stream, frame, pad=6)
        webp = os.path.join(out, "pager.webp")
        log("encoding pager.webp (crop {2}x{3} at {0},{1})".format(*crop))
        encode_pager(raw, webp, crop, skip)
        results.append((webp, "animated WebP"))

    print()
    for path, what in results + [(raw, "raw recording, kept for re-encoding")]:
        print(f"  {path}  {human(os.path.getsize(path))}  {what}")
    if os.path.getsize(demo) > GITHUB_VIDEO_LIMIT:
        print(f"\nwarning: demo.mp4 is over GitHub's 10 MB attachment limit; try --width 960 or a shorter --pause")
    print("\nFor the README: drag demo.mp4 into the README editor on github.com (or an issue) and put the "
          "https://github.com/user-attachments/assets/... link it gives you on its own line. "
          "pager.webp can be committed and shown with an <img> tag.")


if __name__ == "__main__":
    main()
