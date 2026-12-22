# Packaging: CrossBar

Builds a **parallel** compositor under `/opt/crossbar`. Stock `kwin-wayland`
stays on the system.

| Script | Purpose |
|---|---|
| `scripts/install-build-deps-ubuntu.sh` | apt deps (26.10 on `crossbar`, 26.04 LTS on `plasma-6.6`) |
| `scripts/build.sh` | cmake + ninja → `build-ic/` |
| `scripts/build-deb.sh` | install + `dpkg-deb` → `dist/*.deb` |
| `scripts/test-package.sh` (+ `test-package-*.py`, `vnc-screenshot.py`) | the package test CI runs (see `docs/TESTING.md`); not shipped |
| `../plasmoids/com.michaelrooplall.crossbar.pager/` | Bundled CrossBar Pager (in `.deb`) |
| `icons/crossbar-pager.svg` | the pager's theme icon (installed to `/usr/share/icons/hicolor/scalable/apps/`); drawn by `icons/make-icon.py`, which is not shipped |
| `demo/record-demo.py` | records a demo of a running CrossBar session: `demo.mp4` for the README and an animated `pager.webp` close-up (`--help`); not shipped |
| `bin/crossbar-session` | login session: runtime-dir drop-in, then Plasma (nothing persistent) |
| `etc/crossbar-session.sh` | `/etc/xdg/plasma-workspace/env/`; applies env only when `CROSSBAR_SESSION=1` |
| `bin/crossbar` | user command: `status`, `enable` / `disable` (advanced always-on mode), `--version` |
| `scripts/trim-prefix.sh` | drop developer files and stock duplicates from a staged install, strip debug info |
| `sessions/plasma-crossbar.desktop` | SDDM session entry |
| `arch/PKGBUILD` | Arch starter |

Tests and the 1-2-2-1 fixture: [`../docs/TESTING.md`](../docs/TESTING.md).

Version string for packages: `VERSION` file (e.g. `1.0.0`), combined with
KWin `PROJECT_VERSION` from CMakeLists.txt.

GitHub Actions: see `../.github/workflows/`.
