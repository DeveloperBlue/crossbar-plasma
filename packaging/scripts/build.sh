#!/usr/bin/env bash
# Configure and build Independent Columns (KWin) for a prefix install.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PREFIX="${PREFIX:-/opt/independent-columns}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build-ic}"
BUILD_TYPE="${BUILD_TYPE:-RelWithDebInfo}"
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

# RPATH so kwin_wayland finds libkwin in the prefix without polluting the system.
# shellcheck disable=SC2086
cmake "$ROOT" \
  -G Ninja \
  -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_INSTALL_RPATH="$PREFIX/lib/$(uname -m)-linux-gnu;$PREFIX/lib" \
  -DCMAKE_BUILD_RPATH_USE_ORIGIN=ON \
  -DBUILD_TESTING=OFF \
  ${CMAKE_EXTRA_ARGS:-}

cmake --build . -j"$JOBS"
echo "Build complete: $BUILD_DIR"
echo "Install with: DESTDIR=... cmake --install $BUILD_DIR"
echo "Or:           packaging/scripts/build-deb.sh"
