#!/usr/bin/env bash
# Reduce a staged CrossBar install to what end users need.
#
# Usage: trim-prefix.sh <staged-prefix>   (e.g. "$STAGE/opt/crossbar")
#
# Kept: the compositor, libkwin, every KWin plugin and QML module (they link
# libkwin's private ABI, so stock copies are not safe to mix in), the patched
# Virtual Desktops settings page, KWin's runtime data, and helper binaries.
# Dropped: developer files, settings pages we do not change, and data that
# stock kwin-common / kwin-data already install under /usr (translations,
# docs, icons, desktop files, D-Bus interface XML, notifications, ...).
# Everything left is stripped of debug info.
set -euo pipefail

P="${1:?usage: trim-prefix.sh <staged-prefix>}"
LIB="$P/lib/$(uname -m)-linux-gnu"
[[ -d "$LIB" ]] || LIB="$P/lib"

# Developer files.
rm -rf "$P/include" "$LIB/cmake"
rm -f "$LIB"/libkwin.so "$LIB"/libkcmkwincommon.so

# Unrelated or duplicate binaries (the session uses /usr/bin/kwin_wayland_wrapper).
rm -f "$P/bin/kwin_wayland_wrapper" "$P/bin/kwindowprop"

# Settings pages: keep only the patched Virtual Desktops page.
if [[ -d "$LIB/plugins/plasma/kcms" ]]; then
  find "$LIB/plugins/plasma/kcms" -name '*.so' ! -name 'kcm_kwin_virtualdesktops.so' -delete
  find "$LIB/plugins/plasma/kcms" -type d -empty -delete
fi
rm -rf "$LIB/plugins/kf6/packagestructure"
rm -rf "$LIB/kconf_update_bin" "$P/lib/systemd"

# Data duplicated by stock kwin-data / kwin-common.
for d in locale doc icons applications dbus-1 knsrcfiles krunner \
  knotifications6 qlogging-categories6 config.kcfg kconf_update; do
  rm -rf "${P:?}/share/$d"
done

# Strip debug info (dynamic symbols stay intact).
find "$P" -type f \( -name '*.so' -o -name '*.so.*' -o -path '*/bin/*' -o -path '*/libexec/*' \) \
  -exec sh -c 'for f; do
    if [ "$(head -c 4 "$f" | od -An -c | tr -d " ")" = "177ELF" ]; then
      strip --strip-unneeded "$f"
    fi
  done' sh {} +

find "$P" -type d -empty -delete
