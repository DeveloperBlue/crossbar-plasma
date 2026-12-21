#!/usr/bin/env bash
# Produce an Ubuntu/Debian .deb that installs CrossBar to /opt/crossbar,
# alongside stock KWin (no Conflicts with kwin-wayland).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PKG_ROOT="$ROOT/packaging"
PKG_NAME="crossbar-plasma"
CB_VERSION="$(tr -d ' \n' <"$PKG_ROOT/VERSION")"
KWIN_VERSION="$(sed -n 's/set(PROJECT_VERSION "\([^"]*\)").*/\1/p' "$ROOT/CMakeLists.txt" | head -1)"
DISTRO_ID="$(. /etc/os-release && echo "${ID}")"
DISTRO_VERSION="$(. /etc/os-release && echo "${VERSION_ID}")"
ARCH="$(dpkg --print-architecture)"
PREFIX="${PREFIX:-/opt/crossbar}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build-ic}"
STAGE="${STAGE:-$ROOT/build-ic-stage}"
OUT_DIR="${OUT_DIR:-$ROOT/dist}"
REPO="${GITHUB_REPOSITORY:-DeveloperBlue/crossbar-plasma}"

# Debian/Ubuntu kwin packages carry epoch 4; without it any version satisfies ">=".
# A KWin build only runs on its own Plasma series, so also cap below the next minor.
KWIN_EPOCH="${KWIN_EPOCH:-4}"
IFS=. read -r KWIN_MAJOR KWIN_MINOR _ <<<"$KWIN_VERSION"
KWIN_NEXT_SERIES="${KWIN_MAJOR}.$((KWIN_MINOR + 1))"
kwin_dep() {
  echo "$1 (>= ${KWIN_EPOCH}:${KWIN_VERSION}), $1 (<< ${KWIN_EPOCH}:${KWIN_NEXT_SERIES}~)"
}

DEB_PKG_VERSION="${CB_VERSION}+kwin${KWIN_VERSION}-1"
DEB_NAME="${PKG_NAME}_${DEB_PKG_VERSION}_${DISTRO_ID}${DISTRO_VERSION}_${ARCH}.deb"

echo "==> CrossBar ${CB_VERSION} (KWin ${KWIN_VERSION}) -> ${DEB_NAME}"

if [[ ! -f "$BUILD_DIR/build.ninja" && ! -f "$BUILD_DIR/Makefile" ]]; then
  PREFIX="$PREFIX" BUILD_DIR="$BUILD_DIR" "$PKG_ROOT/scripts/build.sh"
fi

rm -rf "$STAGE"
mkdir -p "$STAGE$PREFIX" "$STAGE/usr/bin" "$STAGE/usr/share/wayland-sessions" \
  "$STAGE/etc/xdg/plasma-workspace/env" \
  "$STAGE/usr/share/doc/${PKG_NAME}" "$STAGE/DEBIAN"

DESTDIR="$STAGE" cmake --install "$BUILD_DIR"
# Trimming deletes empty directories, so create package-owned ones afterwards.
"$PKG_ROOT/scripts/trim-prefix.sh" "$STAGE$PREFIX"
mkdir -p "$STAGE$PREFIX/share/crossbar"

install -D -m 0755 "$PKG_ROOT/bin/crossbar" "$STAGE$PREFIX/bin/crossbar"
install -D -m 0755 "$PKG_ROOT/bin/crossbar-session" "$STAGE$PREFIX/libexec/crossbar-session"
ln -sfn "$PREFIX/bin/crossbar" "$STAGE/usr/bin/crossbar"
echo "$CB_VERSION" >"$STAGE$PREFIX/share/crossbar/VERSION"

install -m 0644 "$PKG_ROOT/sessions/plasma-crossbar.desktop" \
  "$STAGE/usr/share/wayland-sessions/"
# Session-only environment (no-op unless CROSSBAR_SESSION=1).
install -m 0644 "$PKG_ROOT/etc/crossbar-session.sh" \
  "$STAGE/etc/xdg/plasma-workspace/env/crossbar-session.sh"

# Pager icon (theme icon "crossbar-pager", named in the pager's metadata.json).
install -Dm 0644 "$PKG_ROOT/icons/crossbar-pager.svg" \
  "$STAGE/usr/share/icons/hicolor/scalable/apps/crossbar-pager.svg"

# Bundled plasmoid (in-tree). Override with PAGER_PACKAGE_DIR if needed.
PAGER_PLUGIN_ID="com.michaelrooplall.crossbar.pager"
PAGER_PACKAGE_DIR="${PAGER_PACKAGE_DIR:-$ROOT/plasmoids/${PAGER_PLUGIN_ID}}"
if [[ -d "$PAGER_PACKAGE_DIR" && -f "$PAGER_PACKAGE_DIR/metadata.json" ]]; then
  PLASMOID_DEST="$STAGE$PREFIX/share/plasma/plasmoids/${PAGER_PLUGIN_ID}"
  mkdir -p "$PLASMOID_DEST"
  # Copy package files only (skip install helper scripts).
  cp -a "$PAGER_PACKAGE_DIR/contents" "$PLASMOID_DEST/"
  # The pager's About page shows this version, so it follows the package's.
  sed "s/^\(\s*\"Version\": \)\"[^\"]*\"/\1\"${CB_VERSION}\"/" \
    "$PAGER_PACKAGE_DIR/metadata.json" >"$PLASMOID_DEST/metadata.json"
  mkdir -p "$STAGE/usr/share/plasma/plasmoids"
  ln -sfn "$PREFIX/share/plasma/plasmoids/${PAGER_PLUGIN_ID}" \
    "$STAGE/usr/share/plasma/plasmoids/${PAGER_PLUGIN_ID}"
  echo "Bundled CrossBar Pager (${PAGER_PLUGIN_ID}) from $PAGER_PACKAGE_DIR"
else
  echo "WARNING: CrossBar Pager not found at $PAGER_PACKAGE_DIR" >&2
fi

cat >"$STAGE/usr/share/doc/${PKG_NAME}/README.Debian" <<EOF
CrossBar ${CB_VERSION} (based on KWin ${KWIN_VERSION})

Crossbar-style virtual desktops for KDE Plasma.

Installs alongside stock KWin under ${PREFIX}; /usr/bin/kwin_wayland is
not replaced. Developer files (headers, CMake config) are not included;
build from source if you need them.

Use CrossBar:
  log out, pick "Plasma CrossBar (Wayland)" at the login screen, log in

Go back to stock KWin:
  log out, pick "Plasma (Wayland)" at the login screen
  (the CrossBar session writes nothing persistent)

Advanced (login managers without the session entry):
  crossbar enable    # CrossBar for every Plasma login of your user
  crossbar disable   # undo, then log out and back in

Built for: ${DISTRO_ID} ${DISTRO_VERSION} (${ARCH})
EOF

INSTALLED_SIZE="$(du -sk "$STAGE$PREFIX" | awk '{print $1}')"

# The pager talks to KWin through plasma-workspace's D-Bus QML module.
cat >"$STAGE/DEBIAN/control" <<EOF
Package: ${PKG_NAME}
Version: ${DEB_PKG_VERSION}
Section: x11
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE}
Maintainer: CrossBar packagers <noreply@localhost>
Depends: $(kwin_dep kwin-wayland), $(kwin_dep kwin-common), $(kwin_dep kwin-data), plasma-workspace
Homepage: https://github.com/${REPO}
Description: Crossbar-style virtual desktops for KDE Plasma
 CrossBar lets each column of virtual desktops have its own height and
 remember its own position. It ships the CrossBar compositor (a KWin
 build), its Virtual Desktops settings page, and the CrossBar Pager under
 ${PREFIX}; stock KWin stays installed. Choose the "Plasma CrossBar
 (Wayland)" login session to use it, or "Plasma (Wayland)" for stock KWin.
EOF

cat >"$STAGE/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
echo "CrossBar installed. Log out and choose 'Plasma CrossBar (Wayland)' at the login screen."
echo "Choose 'Plasma (Wayland)' to go back to stock KWin."
EOF
chmod 0755 "$STAGE/DEBIAN/postinst"

mkdir -p "$OUT_DIR"
DEB_PATH="$OUT_DIR/$DEB_NAME"
dpkg-deb --root-owner-group --build "$STAGE" "$DEB_PATH"
echo "Wrote $DEB_PATH"
ls -lh "$DEB_PATH"
