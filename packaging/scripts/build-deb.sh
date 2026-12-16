#!/usr/bin/env bash
# Produce an Ubuntu/Debian .deb that installs to /opt/independent-columns
# and does NOT Conflict with stock kwin (parallel + enable/disable model).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PKG_ROOT="$ROOT/packaging"
IC_VERSION="$(tr -d ' \n' <"$PKG_ROOT/VERSION")"
KWIN_VERSION="$(sed -n 's/set(PROJECT_VERSION "\([^"]*\)").*/\1/p' "$ROOT/CMakeLists.txt" | head -1)"
DISTRO_ID="$(. /etc/os-release && echo "${ID}")"
DISTRO_VERSION="$(. /etc/os-release && echo "${VERSION_ID}")"
ARCH="$(dpkg --print-architecture)"
PREFIX="${PREFIX:-/opt/independent-columns}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build-ic}"
STAGE="${STAGE:-$ROOT/build-ic-stage}"
OUT_DIR="${OUT_DIR:-$ROOT/dist}"

DEB_VERSION="${IC_VERSION}+kwin${KWIN_VERSION}-1"
# Encode distro in the filename for matrix clarity (not in Debian version epoch).
DEB_NAME="independent-columns-kwin_${DEB_VERSION}_${DISTRO_ID}${DISTRO_VERSION}_${ARCH}.deb"
# Debian version must be valid; keep package version clean:
DEB_PKG_VERSION="${IC_VERSION}+kwin${KWIN_VERSION}-1"

echo "==> Independent Columns ${IC_VERSION} (KWin ${KWIN_VERSION}) → ${DEB_NAME}"

if [[ ! -f "$BUILD_DIR/build.ninja" && ! -f "$BUILD_DIR/Makefile" ]]; then
  PREFIX="$PREFIX" BUILD_DIR="$BUILD_DIR" "$PKG_ROOT/scripts/build.sh"
fi

rm -rf "$STAGE"
mkdir -p "$STAGE$PREFIX" "$STAGE/usr/bin" "$STAGE/usr/share/wayland-sessions" \
  "$STAGE/usr/lib/systemd/user" "$STAGE/usr/share/doc/independent-columns-kwin" \
  "$STAGE$PREFIX/libexec" "$STAGE/DEBIAN"

DESTDIR="$STAGE" cmake --install "$BUILD_DIR"

# Helper tools (also on PATH via /usr/bin symlinks for convenience)
install -m 0755 "$PKG_ROOT/bin/independent-columns-enable" "$STAGE$PREFIX/bin/"
install -m 0755 "$PKG_ROOT/bin/independent-columns-disable" "$STAGE$PREFIX/bin/"
install -m 0755 "$PKG_ROOT/bin/independent-columns-status" "$STAGE$PREFIX/bin/"
install -m 0755 "$PKG_ROOT/bin/independent-columns-session" "$STAGE$PREFIX/libexec/"
ln -sfn "$PREFIX/bin/independent-columns-enable" "$STAGE/usr/bin/independent-columns-enable"
ln -sfn "$PREFIX/bin/independent-columns-disable" "$STAGE/usr/bin/independent-columns-disable"
ln -sfn "$PREFIX/bin/independent-columns-status" "$STAGE/usr/bin/independent-columns-status"

install -m 0644 "$PKG_ROOT/sessions/plasma-independent-columns.desktop" \
  "$STAGE/usr/share/wayland-sessions/"

# Optional pager plasmoid if provided by the build environment
if [[ -d "${PAGER_PACKAGE_DIR:-}" ]]; then
  PLASMOID_DEST="$STAGE$PREFIX/share/plasma/plasmoids/com.mike.independentcolumns.pager"
  mkdir -p "$PLASMOID_DEST"
  cp -a "$PAGER_PACKAGE_DIR"/. "$PLASMOID_DEST/"
  mkdir -p "$STAGE/usr/share/plasma/plasmoids"
  ln -sfn "$PREFIX/share/plasma/plasmoids/com.mike.independentcolumns.pager" \
    "$STAGE/usr/share/plasma/plasmoids/com.mike.independentcolumns.pager"
fi

cat >"$STAGE/usr/share/doc/independent-columns-kwin/README.Debian" <<EOF
Independent Columns KWin (${IC_VERSION}, based on KWin ${KWIN_VERSION})

This package installs alongside stock kwin-wayland under ${PREFIX}.
It does not replace /usr/bin/kwin_wayland.

After install:
  independent-columns-enable    # or pick "Plasma (Independent Columns)" at login
  log out and back in

Rollback:
  independent-columns-disable
  log out and back in

Built for: ${DISTRO_ID} ${DISTRO_VERSION} (${ARCH})
EOF

# Rough installed size in KiB
INSTALLED_SIZE="$(du -sk "$STAGE$PREFIX" | awk '{print $1}')"

cat >"$STAGE/DEBIAN/control" <<EOF
Package: independent-columns-kwin
Version: ${DEB_PKG_VERSION}
Section: x11
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE}
Maintainer: Independent Columns packagers <noreply@localhost>
Depends: kwin-wayland (>= ${KWIN_VERSION}), kwin-common (>= ${KWIN_VERSION}), plasma-workspace
Recommends: qml6-module-qtquick, qml6-module-qtquick-layouts
Provides: independent-columns-compositor
Homepage: https://github.com/${GITHUB_REPOSITORY:-OWNER/independent-columns}
Description: KWin fork with independent-column virtual desktops
 Plasma virtual desktops where each column has its own height and home
 desktop. Ships a parallel compositor under ${PREFIX}; stock KWin stays
 installed. Enable with independent-columns-enable or the SDDM session
 "Plasma (Independent Columns)".
EOF

cat >"$STAGE/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
echo "Independent Columns installed. Run: independent-columns-enable && log out"
echo "Or choose 'Plasma (Independent Columns)' at the login screen."
EOF
chmod 0755 "$STAGE/DEBIAN/postinst"

mkdir -p "$OUT_DIR"
DEB_PATH="$OUT_DIR/$DEB_NAME"
dpkg-deb --root-owner-group --build "$STAGE" "$DEB_PATH"
echo "Wrote $DEB_PATH"
# Also emit a stable name for CI uploads
cp -f "$DEB_PATH" "$OUT_DIR/independent-columns-kwin_${ARCH}.deb"
ls -lh "$DEB_PATH"
