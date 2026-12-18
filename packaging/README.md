# Packaging: KWin CrossBar

Builds a **parallel** compositor under `/opt/crossbar`. Stock `kwin-wayland`
stays on the system.

| Script | Purpose |
|---|---|
| `scripts/install-build-deps-ubuntu.sh` | apt deps (Ubuntu 26.10) |
| `scripts/build.sh` | cmake + ninja → `build-ic/` |
| `scripts/build-deb.sh` | install + `dpkg-deb` → `dist/*.deb` |
| `scripts/smoke-crossbar-dbus.sh` | Layer B: live D-Bus fixture smoke |
| `scripts/verify-crossbar-visual.sh` | Layer C: visual gate checklist |
| `../plasmoids/com.michaelrooplall.crossbar.pager/` | Bundled CrossBar Pager (in `.deb`) |
| `bin/crossbar-session` | login session: runtime-dir drop-in, then Plasma (nothing persistent) |
| `etc/crossbar-session.sh` | `/etc/xdg/plasma-workspace/env/`; applies env only when `CROSSBAR_SESSION=1` |
| `bin/crossbar-enable` | advanced: persistent user drop-in + env for every login |
| `bin/crossbar-disable` | remove the persistent drop-in / env |
| `sessions/plasma-crossbar.desktop` | SDDM session entry |
| `arch/PKGBUILD` | Arch starter |

Feature verification (1-2-2-1 fixture): [`../docs/VERIFICATION_PLAN.md`](../docs/VERIFICATION_PLAN.md).

Version string for packages: `VERSION` file (e.g. `0.1.0`), combined with
KWin `PROJECT_VERSION` from CMakeLists.txt.

GitHub Actions: see `../.github/workflows/`.
