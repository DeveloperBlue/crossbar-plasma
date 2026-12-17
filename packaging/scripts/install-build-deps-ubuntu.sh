#!/usr/bin/env bash
# Install Ubuntu/Kubuntu build dependencies for KWin CrossBar.
# Tuned for Ubuntu 26.10 / Plasma 6.7.x. Re-run after distro upgrades.
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
export LANG=C.UTF-8
export LC_ALL=C.UTF-8

# Enable deb-src when using Ubuntu deb822 sources (CI containers often omit it).
if [[ -f /etc/apt/sources.list.d/ubuntu.sources ]]; then
  sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/ubuntu.sources || true
elif [[ -f /etc/apt/sources.list ]]; then
  sed -i 's/^# deb-src/deb-src/' /etc/apt/sources.list || true
fi

apt-get update -y

install_pkgs() {
  # shellcheck disable=SC2068
  apt-get install -y --no-install-recommends $@
}

# Prefer source build-deps when deb-src is configured.
if apt-get build-dep -y kwin-wayland; then
  echo "Installed build-deps via apt-get build-dep kwin-wayland"
else
  echo "deb-src unavailable or build-dep failed; installing curated package list"

  ESSENTIAL=(
    build-essential ccache cmake ninja-build pkg-config gettext git ca-certificates
    extra-cmake-modules
    qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-declarative-private-dev
    qt6-tools-dev qt6-tools-dev-tools qt6-wayland-dev qt6-5compat-dev
    libkf6config-dev libkf6coreaddons-dev libkf6crash-dev libkf6dbusaddons-dev
    libkf6globalaccel-dev libkf6i18n-dev libkf6idletime-dev libkf6kcmutils-dev
    libkf6notifications-dev libkf6package-dev libkf6service-dev libkf6svg-dev
    libkf6windowsystem-dev libkf6xmlgui-dev libkf6colorscheme-dev
    libwayland-dev wayland-protocols
    libepoxy-dev libegl1-mesa-dev libgbm-dev libdrm-dev libinput-dev
    libxcb1-dev libxkbcommon-dev libudev-dev
    dpkg-dev fakeroot
  )
  install_pkgs "${ESSENTIAL[@]}"

  OPTIONAL=(
    qt6-wayland-private-dev qt6-sensors-dev qt6-svg-dev
    libkf6configwidgets-dev libkf6iconthemes-dev libkf6newstuff-dev
    libkf6declarative-dev libkf6doctools-dev libkirigami-dev
    libkdecorations3-dev libkglobalacceld-dev libkpipewire-dev libkscreenlocker-dev
    libplasma-dev libplasmaactivities-dev libplasma5support-dev
    libplasma-wayland-protocols-dev plasma-wayland-protocols
    libxcb-composite0-dev libxcb-damage0-dev libxcb-glx0-dev
    libxcb-icccm4-dev libxcb-image0-dev libxcb-keysyms1-dev libxcb-present-dev
    libxcb-randr0-dev libxcb-render0-dev libxcb-shape0-dev libxcb-shm0-dev
    libxcb-xfixes0-dev libxcb-xinerama0-dev libxcb-xinput-dev libxcb-xkb-dev
    libxkbcommon-x11-dev libx11-xcb-dev
    libdisplay-info-dev libeis-dev libqaccessibilityclient-qt6-dev
    libcanberra-dev libpipewire-0.3-dev liblcms2-dev libfftw3-dev
    kwin-dev libcap2-bin
  )
  for pkg in "${OPTIONAL[@]}"; do
    if apt-cache show "$pkg" >/dev/null 2>&1; then
      apt-get install -y --no-install-recommends "$pkg" || true
    else
      echo "skip missing package: $pkg"
    fi
  done
fi

# Always ensure packages that cmake REQUIRES early (even if build-dep ran).
install_pkgs build-essential ccache cmake ninja-build pkg-config gettext \
  dpkg-dev fakeroot git ca-certificates \
  qt6-5compat-dev qt6-svg-dev qt6-base-dev qt6-declarative-dev qt6-wayland-dev \
  extra-cmake-modules

# Layer A / BUILD_TESTING: dbus-run-session; libei is separate from libeis (build-dep).
# libeis-dev for KWIN_BUILD_EIS; libei-dev for input-capture autotest when EIS is on.
for pkg in dbus libeis-dev libei-dev; do
  if apt-cache show "$pkg" >/dev/null 2>&1; then
    apt-get install -y --no-install-recommends "$pkg" || true
  fi
done

echo "Build dependencies ready."
