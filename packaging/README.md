# Packaging — KWin CrossBar

Builds a **parallel** compositor under `/opt/crossbar`. Stock `kwin-wayland`
stays on the system.

| Script | Purpose |
|---|---|
| `scripts/install-build-deps-ubuntu.sh` | apt deps (Ubuntu 26.10) |
| `scripts/build.sh` | cmake + ninja → `build-ic/` |
| `scripts/build-deb.sh` | install + `dpkg-deb` → `dist/*.deb` |
| `bin/crossbar-enable` | user systemd drop-in + Plasma env |
| `bin/crossbar-disable` | remove drop-in / env |
| `sessions/plasma-crossbar.desktop` | SDDM session entry |
| `arch/PKGBUILD` | Arch starter |

Version string for packages: `VERSION` file (e.g. `0.1.0`), combined with
KWin `PROJECT_VERSION` from CMakeLists.txt.

GitHub Actions: see `../.github/workflows/`.
