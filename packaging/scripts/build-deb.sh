#!/usr/bin/env bash
# Produce an Ubuntu/Debian .deb that installs to /opt/crossbar
# and does NOT Conflict with stock kwin (parallel + enable/disable model).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PKG_ROOT="$ROOT/packaging"
IC_VERSION="$(tr -d ' \n' <"$PKG_ROOT/VERSION")"
KWIN_VERSION="$(sed -n 's/set(PROJECT_VERSION "\([^"]*\)").*/\1/p' "$ROOT/CMakeLists.txt" | head -1)"
DISTRO_ID="$(. /etc/os-release && echo "${ID}")"
DISTRO_VERSION="$(. /etc/os-release && echo "${VERSION_ID}")"
ARCH="$(dpkg --print-architecture)"
PREFIX="${PREFIX:-/opt/crossbar}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build-ic}"
STAGE="${STAGE:-$ROOT/build-ic-stage}"
OUT_DIR="${OUT_DIR:-$ROOT/dist}"

DEB_NAME="crossbar-kwin_${IC_VERSION}+kwin${KWIN_VERSION}-1_${DISTRO_ID}${DISTRO_VERSION}_${ARCH}.deb"
DEB_PKG_VERSION="${IC_VERSION}+kwin${KWIN_VERSION}-1"

echo "==> KWin CrossBar ${IC_VERSION} (KWin ${KWIN_VERSION}) → ${DEB_NAME}"

if [[ ! -f "$BUILD_DIR/build.ninja" && ! -f "$BUILD_DIR/Makefile" ]]; then
  PREFIX="$PREFIX" BUILD_DIR="$BUILD_DIR" "$PKG_ROOT/scripts/build.sh"
fi

rm -rf "$STAGE"
mkdir -p "$STAGE$PREFIX" "$STAGE/usr/bin" "$STAGE/usr/share/wayland-sessions" \
  "$STAGE/etc/xdg/plasma-workspace/env" \
  "$STAGE/usr/share/doc/crossbar-kwin" \
  "$STAGE$PREFIX/libexec" "$STAGE/DEBIAN"

DESTDIR="$STAGE" cmake --install "$BUILD_DIR"

install -m 0755 "$PKG_ROOT/bin/crossbar-enable" "$STAGE$PREFIX/bin/"
install -m 0755 "$PKG_ROOT/bin/crossbar-disable" "$STAGE$PREFIX/bin/"
install -m 0755 "$PKG_ROOT/bin/crossbar-status" "$STAGE$PREFIX/bin/"
install -m 0755 "$PKG_ROOT/bin/crossbar-session" "$STAGE$PREFIX/libexec/"
ln -sfn "$PREFIX/bin/crossbar-enable" "$STAGE/usr/bin/crossbar-enable"
ln -sfn "$PREFIX/bin/crossbar-disable" "$STAGE/usr/bin/crossbar-disable"
ln -sfn "$PREFIX/bin/crossbar-status" "$STAGE/usr/bin/crossbar-status"

install -m 0644 "$PKG_ROOT/sessions/plasma-crossbar.desktop" \
  "$STAGE/usr/share/wayland-sessions/"
# Session-only environment (no-op unless CROSSBAR_SESSION=1).
install -m 0644 "$PKG_ROOT/etc/crossbar-session.sh" \
  "$STAGE/etc/xdg/plasma-workspace/env/crossbar-session.sh"

# Bundled plasmoid (in-tree). Override with PAGER_PACKAGE_DIR if needed.
PAGER_PLUGIN_ID="com.michaelrooplall.crossbar.pager"
PAGER_PACKAGE_DIR="${PAGER_PACKAGE_DIR:-$ROOT/plasmoids/${PAGER_PLUGIN_ID}}"
if [[ -d "$PAGER_PACKAGE_DIR" && -f "$PAGER_PACKAGE_DIR/metadata.json" ]]; then
  PLASMOID_DEST="$STAGE$PREFIX/share/plasma/plasmoids/${PAGER_PLUGIN_ID}"
  mkdir -p "$PLASMOID_DEST"
  # Copy package files only (skip install helper scripts).
  cp -a "$PAGER_PACKAGE_DIR/contents" "$PLASMOID_DEST/"
  cp -a "$PAGER_PACKAGE_DIR/metadata.json" "$PLASMOID_DEST/"
  mkdir -p "$STAGE/usr/share/plasma/plasmoids"
  ln -sfn "$PREFIX/share/plasma/plasmoids/${PAGER_PLUGIN_ID}" \
    "$STAGE/usr/share/plasma/plasmoids/${PAGER_PLUGIN_ID}"
  echo "Bundled CrossBar Pager (${PAGER_PLUGIN_ID}) from $PAGER_PACKAGE_DIR"
else
  echo "WARNING: CrossBar Pager not found at $PAGER_PACKAGE_DIR" >&2
fi

cat >"$STAGE/usr/share/doc/crossbar-kwin/README.Debian" <<EOF
KWin CrossBar (${IC_VERSION}, based on KWin ${KWIN_VERSION})

Cross-bar style virtual desktops. Columns move independently.

This package installs alongside stock kwin-wayland under ${PREFIX}.
It does not replace /usr/bin/kwin_wayland.

After install:
  log out, pick "Plasma CrossBar (Wayland)" at the login screen, log in

Go back to stock KWin:
  log out, pick "Plasma (Wayland)" at the login screen
  (the CrossBar session writes nothing persistent)

Advanced (login managers without the session entry):
  crossbar-enable    # CrossBar for every Plasma login of your user
  crossbar-disable   # undo, then log out and back in

Built for: ${DISTRO_ID} ${DISTRO_VERSION} (${ARCH})
EOF

INSTALLED_SIZE="$(du -sk "$STAGE$PREFIX" | awk '{print $1}')"

cat >"$STAGE/DEBIAN/control" <<EOF
Package: crossbar-kwin
Version: ${DEB_PKG_VERSION}
Section: x11
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE}
Maintainer: CrossBar packagers <noreply@localhost>
Depends: kwin-wayland (>= ${KWIN_VERSION}), kwin-common (>= ${KWIN_VERSION}), plasma-workspace
Recommends: qml6-module-qtquick, qml6-module-qtquick-layouts
Provides: crossbar-compositor
Homepage: https://github.com/${GITHUB_REPOSITORY:-OWNER/kwin-crossbar}
Description: KWin CrossBar — cross-bar style virtual desktops
 Cross-bar style virtual desktops. Columns move independently.
 Ships a parallel compositor under ${PREFIX}; stock KWin stays
 installed. Choose the "Plasma CrossBar (Wayland)" login session to use
 it, or "Plasma (Wayland)" for stock KWin.
EOF

cat >"$STAGE/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
echo "KWin CrossBar installed. Log out and choose 'Plasma CrossBar (Wayland)' at the login screen."
echo "Choose 'Plasma (Wayland)' to go back to stock KWin. Advanced: crossbar-enable / crossbar-disable."
EOF
chmod 0755 "$STAGE/DEBIAN/postinst"

mkdir -p "$OUT_DIR"
DEB_PATH="$OUT_DIR/$DEB_NAME"
dpkg-deb --root-owner-group --build "$STAGE" "$DEB_PATH"
echo "Wrote $DEB_PATH"
cp -f "$DEB_PATH" "$OUT_DIR/crossbar-kwin_${ARCH}.deb"
ls -lh "$DEB_PATH"
