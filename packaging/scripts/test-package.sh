#!/usr/bin/env bash
# Install a CrossBar .deb in a disposable Ubuntu container and test the installed
# result: install, compositor, navigation and D-Bus, settings page (with
# screenshots), the settings page driven through its accessibility tree, the
# CrossBar Pager on a plasmashell panel, and the session launcher. See
# docs/TESTING.md.
#
# Usage (as root, in a throwaway container):
#   docker run --rm -v "$PWD":/src ubuntu:26.04 \
#     /src/packaging/scripts/test-package.sh /src/dist/crossbar-plasma_*.deb /src/package-test-out
#
# It changes system files (dpkg diversions, stubs), so it refuses to run outside
# a container unless CROSSBAR_TEST_DISPOSABLE=1 is set.
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "usage: $0 CROSSBAR.deb [OUT_DIR]" >&2
  exit 2
fi
if [[ ! -f /.dockerenv && "${CROSSBAR_TEST_DISPOSABLE:-0}" != "1" ]]; then
  echo "test-package.sh changes system files; run it in a throwaway container" >&2
  echo "(or set CROSSBAR_TEST_DISPOSABLE=1 if this machine is disposable)." >&2
  exit 2
fi
if [[ $EUID -ne 0 ]]; then
  echo "test-package.sh must run as root (it installs the package)" >&2
  exit 2
fi

DEB="$(realpath "$1")"
OUT="$(realpath -m "${2:-package-test-out}")"
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
PREFIX=/opt/crossbar
PAGER_ID=com.michaelrooplall.crossbar.pager
OUTPUT_NAME=Virtual-0
VNC_PORT=5900
SUMMARY="$OUT/summary.md"

mkdir -p "$OUT"
: >"$SUMMARY"

STAGE=""
stage() {
  STAGE="$1"
  echo
  echo "=== $STAGE"
  printf '\n### %s\n\n' "$STAGE" >>"$SUMMARY"
}
pass() {
  echo "PASS: $*"
  echo "- PASS: $*" >>"$SUMMARY"
}
fail() {
  echo "FAIL: $*" >&2
  echo "- **FAIL: $***" >>"$SUMMARY"
  exit 1
}
check() { # check "description" command...
  local what="$1"
  shift
  if "$@"; then pass "$what"; else fail "$what"; fi
}
# Run a Python checker and copy its PASS/FAIL lines into the summary.
run_checker() { # run_checker SCRIPT COMMAND [ARGS...]
  local script="$1" status=0
  shift
  python3 "$SCRIPTS/$script" "$@" >"$OUT/py.out" 2>&1 || status=$?
  cat "$OUT/py.out"
  sed -n 's/^PASS: \(.*\)/- PASS: \1/p; s/^FAIL: \(.*\)/- **FAIL: \1**/p' "$OUT/py.out" >>"$SUMMARY"
  [[ $status -eq 0 ]] || fail "$STAGE: $1 checks failed (see above)"
}
py_check() { run_checker test-package-dbus.py "$@"; }
ui_check() { run_checker test-package-ui.py "$@"; }
pager_check() { run_checker test-package-pager.py "$@"; }

QML_ERRORS='TypeError|ReferenceError|is not a type|is not installed|Cannot assign|Unable to assign|failed to load component|Error loading QML'
check_qml_log() { # check_qml_log LOG NAME
  if grep -E "$QML_ERRORS" "$1" >"$OUT/qml-errors-$2.txt"; then
    cat "$OUT/qml-errors-$2.txt"
    fail "settings page has QML errors (see qml-errors-$2.txt)"
  fi
  pass "settings page has no QML errors ($(basename "$1"))"
}
stop_kcm() {
  kill "$KCM_PID" 2>/dev/null || true
  wait "$KCM_PID" 2>/dev/null || true
  KCM_PID=""
}

KWIN_PID=""
KCM_PID=""
PLASMA_PID=""
KAMD_PID=""
cleanup() {
  [[ -n "$KCM_PID" ]] && kill "$KCM_PID" 2>/dev/null || true
  [[ -n "$PLASMA_PID" ]] && kill "$PLASMA_PID" 2>/dev/null || true
  [[ -n "$KAMD_PID" ]] && kill "$KAMD_PID" 2>/dev/null || true
  [[ -n "$KWIN_PID" ]] && kill "$KWIN_PID" 2>/dev/null || true
  [[ -n "${DBUS_SESSION_BUS_PID:-}" ]] && kill "$DBUS_SESSION_BUS_PID" 2>/dev/null || true
}
trap cleanup EXIT

# --------------------------------------------------------------------------
stage "1. Install"

export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8
echo "Installing $(basename "$DEB") (log: $OUT/apt.log)"
{
  apt-get update -y
  # Default apt behaviour (with Recommends), as a user's "apt install ./x.deb".
  apt-get install -y "$DEB"
} >"$OUT/apt.log" 2>&1 || fail "apt install of $(basename "$DEB") (see apt.log)"
pass "apt installs $(basename "$DEB") and its dependencies"

check "dpkg reports crossbar-plasma installed" \
  test "$(dpkg-query -W -f='${Status}' crossbar-plasma)" = "install ok installed"
DEPENDS="$(dpkg-query -W -f='${Depends}' crossbar-plasma)"
check "Depends pins kwin-wayland to one Plasma series (epoch 4, >= and <<)" \
  grep -qE 'kwin-wayland \(>= 4:[0-9.]+\).*kwin-wayland \(<< 4:[0-9.]+~\)' <<<"$DEPENDS"
check "the pager's D-Bus QML module (from plasma-workspace) is installed" \
  test -f "/usr/lib/$(uname -m)-linux-gnu/qt6/qml/org/kde/plasma/workspace/dbus/qmldir"

{
  # Test tools only: kcmshell6, dbus-daemon, gdbus, python3-gi for the D-Bus
  # checks, and the accessibility bus plus its Python bindings to drive the
  # settings page and the pager.
  apt-get install -y --no-install-recommends kde-cli-tools dbus libglib2.0-bin python3-gi \
    at-spi2-core gir1.2-atspi-2.0
} >>"$OUT/apt.log" 2>&1 || fail "apt install of the test tools (see apt.log)"
pass "apt installs the test tools"
check "$PREFIX/bin/kwin_wayland is executable" test -x "$PREFIX/bin/kwin_wayland"
check "/usr/bin/crossbar resolves to $PREFIX/bin/crossbar" \
  test "$(readlink -f /usr/bin/crossbar)" = "$PREFIX/bin/crossbar"
check "crossbar help exits 0" crossbar help >/dev/null
SESSION_DESKTOP=/usr/share/wayland-sessions/plasma-crossbar.desktop
check "session entry $SESSION_DESKTOP exists" test -f "$SESSION_DESKTOP"
for key in Exec TryExec; do
  target="$(sed -n "s/^$key=//p" "$SESSION_DESKTOP" | head -1)"
  check "session entry $key=$target is executable" test -x "$target"
done
check "session environment script is installed" \
  test -f /etc/xdg/plasma-workspace/env/crossbar-session.sh
PAGER_META="/usr/share/plasma/plasmoids/$PAGER_ID/metadata.json"
check "pager metadata resolves at $PAGER_META" test -f "$PAGER_META"
check "pager Id is $PAGER_ID" \
  test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["KPlugin"]["Id"])' "$PAGER_META")" = "$PAGER_ID"
check "pager About page version is the package version" \
  test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["KPlugin"]["Version"])' "$PAGER_META")" = "$(tr -d ' \n' <"$PREFIX/share/crossbar/VERSION")"
check "pager icon is installed in the hicolor theme" \
  test -f /usr/share/icons/hicolor/scalable/apps/crossbar-pager.svg
check "pager About page has a bug report link and authors" \
  python3 -c 'import json,sys; k=json.load(open(sys.argv[1]))["KPlugin"]; sys.exit(0 if k.get("BugReportUrl") and k.get("Authors") and k.get("Copyright") else 1)' "$PAGER_META"

# --------------------------------------------------------------------------
stage "2. Installed compositor"

export CROSSBAR_SESSION=1
# shellcheck disable=SC1091
. /etc/xdg/plasma-workspace/env/crossbar-session.sh
XDG_RUNTIME_DIR="$(mktemp -d /tmp/xdg-runtime-XXXXXX)"
WAYLAND_SOCKET=wayland-crossbar-test
export XDG_RUNTIME_DIR
chmod 700 "$XDG_RUNTIME_DIR"
eval "$(dbus-daemon --session --fork --print-address=1 --print-pid=1 |
  { read -r addr; read -r pid; echo "export DBUS_SESSION_BUS_ADDRESS='$addr' DBUS_SESSION_BUS_PID=$pid"; })"

# console.log from the navigation scripts is the "step done" marker. The pager
# stage right-clicks through KWin's fake input protocol, which KWin otherwise
# only offers to clients whose .desktop file asks for it.
KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 QT_LOGGING_RULES="js.debug=true" \
  "$PREFIX/bin/kwin_wayland" --virtual --no-lockscreen \
  --socket "$WAYLAND_SOCKET" --width 1280 --height 800 >"$OUT/kwin.log" 2>&1 &
KWIN_PID=$!
py_check wait
check "kwin_wayland still running" kill -0 "$KWIN_PID"
check "kwin_wayland loaded $PREFIX's libkwin" \
  grep -qE " $PREFIX/lib/[^ ]*libkwin\.so" "/proc/$KWIN_PID/maps"
check "kwin_wayland did not load stock libkwin" \
  bash -c "! grep -qE ' /usr/lib/[^ ]*libkwin\.so' /proc/$KWIN_PID/maps"

# --------------------------------------------------------------------------
stage "3. Core features"

py_check navigation "$OUT/kwin.log"
py_check per-output "$OUTPUT_NAME"

# --------------------------------------------------------------------------
stage "4. Settings page"

screenshot() { # screenshot NAME
  local file="$OUT/$1.png" colors
  python3 "$SCRIPTS/vnc-screenshot.py" "$file" "$VNC_PORT" 3 >"$OUT/vnc.out" 2>&1 ||
    { cat "$OUT/vnc.out"; fail "screenshot $1.png"; }
  colors="$(sed -n 's/.*colors=\([0-9]*\).*/\1/p' "$OUT/vnc.out")"
  pass "screenshot $1.png ($colors colours)"
  if [[ "${colors:-0}" -le 1 ]]; then
    echo "WARN: $1.png is a single colour; the page may not have drawn"
    echo "- WARN: $1.png is a single colour; the page may not have drawn" >>"$SUMMARY"
  fi
}

py_check set-layout 1,2,2,1 0,1,0,0
QT_QPA_PLATFORM="vnc:size=1100x760,port=$VNC_PORT" kcmshell6 kcm_kwin_virtualdesktops \
  >"$OUT/kcmshell6.log" 2>&1 &
KCM_PID=$!
for _ in $(seq 1 60); do
  (exec 3<>"/dev/tcp/127.0.0.1/$VNC_PORT") 2>/dev/null && break
  sleep 0.5
done
sleep 8 # let the page load its data over D-Bus and draw
check "kcmshell6 kcm_kwin_virtualdesktops is running" kill -0 "$KCM_PID"
awk '/kcm_kwin_virtualdesktops\.so/ {print $6}' "/proc/$KCM_PID/maps" | sort -u >"$OUT/kcm-plugin.txt"
check "settings page loaded from $PREFIX" grep -q "^$PREFIX/" "$OUT/kcm-plugin.txt"
check "stock settings page not loaded" bash -c "! grep -q '^/usr/' '$OUT/kcm-plugin.txt'"
screenshot kcm-1-2-2-1

check_qml_log "$OUT/kcmshell6.log" vnc
LOOPS="$(grep -c 'Binding loop detected' "$OUT/kcmshell6.log" || true)"
if [[ "$LOOPS" -gt 0 ]]; then
  echo "- Note: $LOOPS QML binding loop warnings (known, main.qml lines 223 and 375)" >>"$SUMMARY"
fi
stop_kcm

# --------------------------------------------------------------------------
stage "5. Settings page, used like a person would"

# The page's own buttons are pressed through its accessibility tree, and the
# result is checked on both sides: KWin over D-Bus, and what the page shows.
# Qt's VNC platform has no accessibility, so here the page is a normal Wayland
# window on the test KWin.
start_kcm() {
  QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY="$WAYLAND_SOCKET" \
    kcmshell6 kcm_kwin_virtualdesktops >>"$OUT/kcmshell6-a11y.log" 2>&1 &
  KCM_PID=$!
}
ui_check reset
start_kcm
ui_check apply-layout "$KCM_PID"
ui_check add-to-existing "$KCM_PID"
ui_check follow-external "$KCM_PID"
ui_check banner "$KCM_PID"
stop_kcm
start_kcm
ui_check matches-kwin "$KCM_PID"
stop_kcm
check_qml_log "$OUT/kcmshell6-a11y.log" a11y

# --------------------------------------------------------------------------
stage "6. CrossBar Pager on a panel"

# Every KWin method the installed pager calls exists on the installed KWin.
# This also covers calls no check below makes (setColumnRow).
PAGER_QML="/usr/share/plasma/plasmoids/$PAGER_ID/contents/ui/main.qml"
VDM_INTROSPECT="$(gdbus introspect --session -d org.kde.KWin -o /VirtualDesktopManager)"
PAGER_METHODS="$(grep -oE 'callKWin\("[A-Za-z]+"' "$PAGER_QML" | cut -d'"' -f2 | sort -u)"
check "found the KWin methods the pager calls" test -n "$PAGER_METHODS"
for method in $PAGER_METHODS; do
  check "KWin has $method, which the pager calls" grep -qE "^ +$method\(" <<<"$VDM_INTROSPECT"
done

# A throwaway plasmashell with an empty config, as a Wayland client of the test
# KWin. It aborts the shell load unless the activity manager is already running,
# so that is started first.
PLASMA_HOME="$(mktemp -d /tmp/plasma-home-XXXXXX)"
# A command, not a function, so that $! is the started process itself.
PLASMA_ENV=(env HOME="$PLASMA_HOME" XDG_CONFIG_HOME="$PLASMA_HOME/.config"
  QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY="$WAYLAND_SOCKET")
has_bus_name() {
  grep -q true <<<"$(gdbus call --session -d org.freedesktop.DBus -o /org/freedesktop/DBus \
    -m org.freedesktop.DBus.NameHasOwner "$1" 2>/dev/null)"
}
KAMD="$(sed -n 's/^Exec=//p' /usr/share/dbus-1/services/org.kde.ActivityManager.service)"
"${PLASMA_ENV[@]}" "$KAMD" >"$OUT/kactivitymanagerd.log" 2>&1 &
KAMD_PID=$!
for _ in $(seq 1 40); do has_bus_name org.kde.ActivityManager && break; sleep 0.25; done
check "activity manager ($KAMD) is on the session bus" has_bus_name org.kde.ActivityManager
py_check set-layout 1,2,2,1 0,1,0,0
"${PLASMA_ENV[@]}" QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 plasmashell --no-respawn >"$OUT/plasmashell.log" 2>&1 &
PLASMA_PID=$!

pager_check add-panel
pager_check loads "$PLASMA_PID"
pager_check layout "$PLASMA_PID"
pager_check click "$PLASMA_PID"
pager_check follows-kwin "$PLASMA_PID" "$OUT/kwin.log"
pager_check follows-layout "$PLASMA_PID"
pager_check menu "$PLASMA_PID"
check "plasmashell still running" kill -0 "$PLASMA_PID"

kill "$PLASMA_PID" "$KAMD_PID" 2>/dev/null || true
wait "$PLASMA_PID" "$KAMD_PID" 2>/dev/null || true
PLASMA_PID=""
KAMD_PID=""
if grep -E "$PAGER_ID.*($QML_ERRORS)" "$OUT/plasmashell.log" >"$OUT/qml-errors-pager.txt"; then
  cat "$OUT/qml-errors-pager.txt"
  fail "pager has QML errors (see qml-errors-pager.txt)"
fi
pass "pager has no QML errors (plasmashell.log)"

# --------------------------------------------------------------------------
stage "7. Session launcher"

STARTPLASMA=/usr/bin/startplasma-wayland
DBUS_RUN=/usr/lib/x86_64-linux-gnu/libexec/plasma-dbus-run-session-if-needed
DROPIN="$XDG_RUNTIME_DIR/systemd/user/plasma-kwin_wayland.service.d/crossbar-session.conf"
STUBS="$(mktemp -d)"
STUBBED=()
stub() { # stub PATH CONTENT: divert PATH and replace it with a script
  local path="$1"
  if [[ -e "$path" ]]; then
    dpkg-divert --local --rename --divert "$path.crossbar-test" --add "$path" >/dev/null
    STUBBED+=("$path")
  fi
  printf '#!/bin/sh\n%s\n' "$2" >"$path"
  chmod 0755 "$path"
}
unstub() {
  local path
  for path in "${STUBBED[@]}"; do
    rm -f "$path"
    dpkg-divert --local --rename --divert "$path.crossbar-test" --remove "$path" >/dev/null
  done
}

stub "$DBUS_RUN" 'exec "$@"'
stub "$STARTPLASMA" "cp \"$DROPIN\" \"$OUT/session-override.conf\"; env | sort >\"$OUT/session-env.txt\""
printf '#!/bin/sh\necho "$*" >>"%s"\n' "$OUT/systemctl.log" >"$STUBS/systemctl"
chmod 0755 "$STUBS/systemctl"
: >"$OUT/systemctl.log"
rm -f "$OUT/session-override.conf" "$OUT/session-env.txt"

status=0
env -u CROSSBAR_SESSION -u CROSSBAR_PREFIX PATH="$STUBS:$PATH" \
  "$PREFIX/libexec/crossbar-session" >"$OUT/session.log" 2>&1 || status=$?
unstub
check "crossbar-session exits 0" test "$status" -eq 0
check "crossbar-session wrote the per-login override before starting Plasma" \
  test -s "$OUT/session-override.conf"
for key in PATH LD_LIBRARY_PATH QT_PLUGIN_PATH QML_IMPORT_PATH QML2_IMPORT_PATH XDG_DATA_DIRS; do
  value="$(sed -n "s/^Environment=$key=//p" "$OUT/session-override.conf")"
  first="${value%%:*}"
  check "override $key starts with an existing $PREFIX path ($first)" \
    bash -c "[[ '$first' == $PREFIX/* && -d '$first' ]]"
done
check "Plasma was started with CROSSBAR_SESSION=1" grep -qx 'CROSSBAR_SESSION=1' "$OUT/session-env.txt"
check "Plasma was started with CROSSBAR_PREFIX=$PREFIX" \
  grep -qx "CROSSBAR_PREFIX=$PREFIX" "$OUT/session-env.txt"
check "override removed after the session ends" test ! -e "$DROPIN"
check "systemctl --user daemon-reload ran at start and at exit" \
  test "$(grep -c -- '--user daemon-reload' "$OUT/systemctl.log")" -ge 2

echo
echo "All package tests passed. Results: $OUT"
printf '\nAll package tests passed.\n' >>"$SUMMARY"
