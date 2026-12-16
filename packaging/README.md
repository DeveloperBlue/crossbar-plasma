# Packaging

Builds a **parallel** Independent Columns compositor under
`/opt/independent-columns`. Stock `kwin-wayland` stays on the system.

| Script | Purpose |
|---|---|
| `scripts/install-build-deps-ubuntu.sh` | apt deps (Ubuntu 26.10) |
| `scripts/build.sh` | cmake + ninja → `build-ic/` |
| `scripts/build-deb.sh` | install + `dpkg-deb` → `dist/*.deb` |
| `bin/independent-columns-enable` | user systemd drop-in + Plasma env |
| `bin/independent-columns-disable` | remove drop-in / env |
| `sessions/plasma-independent-columns.desktop` | SDDM session entry |
| `arch/PKGBUILD` | Arch starter |

Version string for packages: `VERSION` file (e.g. `0.1.0`), combined with
KWin `PROJECT_VERSION` from CMakeLists.txt.

GitHub Actions: see `../.github/workflows/`.
