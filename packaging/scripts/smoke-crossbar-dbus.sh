#!/usr/bin/env bash
# Optional live-session D-Bus smoke (CI covers this through testCrossbarColumnLayout and the package test).
# Requires running CrossBar/KWin (org.kde.KWin on the session bus).
#
# Usage:
#   packaging/scripts/smoke-crossbar-dbus.sh
#   KEEP_LAYOUT=1 packaging/scripts/smoke-crossbar-dbus.sh   # leave 1-2-2-1 applied
set -euo pipefail

DEST="${DEST:-org.kde.KWin}"
OBJ="/VirtualDesktopManager"
IFACE="org.kde.KWin.VirtualDesktopManager"

if ! command -v dbus-send >/dev/null 2>&1; then
  echo "dbus-send is required (package: dbus)" >&2
  exit 1
fi
if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]] && [[ ! -S "/run/user/$(id -u)/bus" ]]; then
  echo "No session D-Bus (DBUS_SESSION_BUS_ADDRESS unset). Run inside a graphical CrossBar session." >&2
  exit 1
fi

prop_get() {
  local name="$1"
  dbus-send --session --dest="$DEST" --print-reply "$OBJ" \
    org.freedesktop.DBus.Properties.Get \
    string:"$IFACE" string:"$name"
}

call_set_layout() {
  # $1 = comma-separated uints for heights (empty = clear)
  # $2 = comma-separated uints for homes
  local heights="${1:-}"
  local homes="${2:-}"
  local h_arg="array:uint32:"
  local o_arg="array:uint32:"
  if [[ -n "$heights" ]]; then
    h_arg+="$heights"
  fi
  if [[ -n "$homes" ]]; then
    o_arg+="$homes"
  fi
  # Empty array: dbus-send wants "array:uint32:" with nothing after the colon.
  dbus-send --session --dest="$DEST" --type=method_call --print-reply \
    "$OBJ" "$IFACE.setColumnLayout" "$h_arg" "$o_arg" >/dev/null
}

extract_uint_list() {
  # Pull uint32 values from a Properties.Get reply into comma-separated form.
  grep -oE 'uint32[[:space:]]+[0-9]+' | awk '{print $2}' | paste -sd, -
}

echo "== CrossBar D-Bus smoke (fixture 1-2-2-1) =="

if ! prop_get count >/dev/null 2>&1; then
  echo "org.kde.KWin VirtualDesktopManager not reachable; start a CrossBar session first." >&2
  exit 1
fi

PREV_HEIGHTS="$(prop_get columnHeights | extract_uint_list || true)"
PREV_HOMES="$(prop_get columnHomes | extract_uint_list || true)"
PREV_CURRENT="$(prop_get current | grep -oE 'string[[:space:]]+"[^"]+"' | head -1 | sed 's/.*"\(.*\)"/\1/' || true)"
echo "Previous: heights=[${PREV_HEIGHTS}] homes=[${PREV_HOMES}] current=${PREV_CURRENT}"

restore() {
  if [[ "${KEEP_LAYOUT:-0}" == "1" ]]; then
    return 0
  fi
  echo "Restoring previous layout…"
  if [[ -n "${PREV_HEIGHTS}" && -n "${PREV_HOMES}" ]]; then
    call_set_layout "$PREV_HEIGHTS" "$PREV_HOMES" || true
  else
    call_set_layout "" "" || true
  fi
  if [[ -n "${PREV_CURRENT}" ]]; then
    dbus-send --session --dest="$DEST" --type=method_call \
      "$OBJ" org.freedesktop.DBus.Properties.Set \
      string:"$IFACE" string:current \
      variant:string:"$PREV_CURRENT" >/dev/null 2>&1 || true
  fi
}
trap restore EXIT

call_set_layout "1,2,2,1" "0,1,0,0"

HEIGHTS_OUT="$(prop_get columnHeights | extract_uint_list)"
HOMES_OUT="$(prop_get columnHomes | extract_uint_list)"
COUNT_OUT="$(prop_get count | grep -oE 'uint32[[:space:]]+[0-9]+' | awk '{print $2}')"
ROWS_OUT="$(prop_get columnRows | extract_uint_list)"

echo "Applied: heights=[$HEIGHTS_OUT] homes=[$HOMES_OUT] count=$COUNT_OUT columnRows=[$ROWS_OUT]"

[[ "$HEIGHTS_OUT" == "1,2,2,1" ]] || { echo "columnHeights mismatch" >&2; exit 1; }
[[ "$HOMES_OUT" == "0,1,0,0" ]] || { echo "columnHomes mismatch" >&2; exit 1; }
[[ "$COUNT_OUT" == "6" ]] || { echo "expected count 6" >&2; exit 1; }
[[ "$ROWS_OUT" == "1,1,1,1" ]] || { echo "expected columnRows 1,1,1,1 (spine)" >&2; exit 1; }

# Switch current to each desktop id in order (A→F) when ids are available.
mapfile -t IDS < <(prop_get desktops | grep -oE 'string[[:space:]]+"[^"]+"' | sed 's/.*"\(.*\)"/\1/' | \
  grep -Ev '^(Id|Name|Position|Icon)$' || true)
# Prefer entries that look like desktop ids (UUID or Desktop_N).
mapfile -t DESK_IDS < <(printf '%s\n' "${IDS[@]}" | grep -E '^[0-9a-fA-F-]{8,}$|^Desktop_' | head -n 6 || true)

if [[ ${#DESK_IDS[@]} -eq 6 ]]; then
  for id in "${DESK_IDS[@]}"; do
    dbus-send --session --dest="$DEST" --type=method_call \
      "$OBJ" org.freedesktop.DBus.Properties.Set \
      string:"$IFACE" string:current variant:string:"$id" >/dev/null
    CUR="$(prop_get current | grep -oE 'string[[:space:]]+"[^"]+"' | head -1 | sed 's/.*"\(.*\)"/\1/')"
    [[ "$CUR" == "$id" ]] || { echo "current mismatch: want $id got $CUR" >&2; exit 1; }
  done
  echo "Switched through all 6 desktops"
else
  echo "Note: could not parse 6 desktop ids; skip switch walk (layout asserts still OK)"
fi

if [[ "${KEEP_LAYOUT:-0}" == "1" ]]; then
  trap - EXIT
  echo "KEEP_LAYOUT=1: leaving 1-2-2-1 applied"
fi

echo "D-Bus smoke OK"
