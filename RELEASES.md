# Releasing KWin CrossBar

Notes on how to ship this fork (KWin + Virtual Desktops KCM) and the
bundled pager plasmoid. Not a full runbook yet — decisions and gaps.

## What we ship

| Artifact | Repo / tree | Role |
|---|---|---|
| Custom KWin (`libkwin`, `kwin_wayland`, KCM) | this tree (`crossbar`) | Compositor + settings UI |
| CrossBar Pager | `plasmoids/com.michaelrooplall.crossbar.pager/` (same tree / `.deb`) | Panel widget |

The **patch** is small (virtual desktops + D-Bus + KCM). The **runtime**
surface is large: layout state lives in `libkwin`, so users must run our
compositor binary/library, not a plasmoid-only install.

Stock Plasma Pager does not understand irregular columns; ship the custom
pager (or document that limitation).

## Target users: “Ubuntu” does not mean GNOME

**Ubuntu** = the OS / package archive (apt, libc, Qt builds, …).  
**Kubuntu** = Ubuntu + Plasma/KDE session by default.  
**KWin** = Plasma’s compositor (comes from the same Ubuntu archive as
`kwin-wayland` on that release).

We target people whose **libs come from Ubuntu’s (or Fedora’s, etc.)
repos and who run Plasma** — i.e. Kubuntu users, or Ubuntu users who
installed Plasma. We are **not** targeting GNOME-on-Ubuntu (Mutter).

Kubuntu and Ubuntu **same release** (e.g. both 26.10) almost always share
the **same `kwin` / Qt / KF packages**. One `.deb` built against Ubuntu
26.10 is what a Kubuntu 26.10 user should install. “Ubuntu build” here
means “built using Ubuntu’s package versions,” not “for the GNOME flavor.”

Example (this machine): Ubuntu 26.10, Plasma/KWin **6.7.5**, Qt **6.11**,
KF **6.29** — aligned with Ubuntu’s packaged 6.7.5, not a mythical single
upstream dep freeze for every distro.

## Recommended shipping model (implemented)

**Parallel prefix package** under `/opt/crossbar` — stock
`kwin-wayland` stays installed. Users run `crossbar-enable` or
pick **Plasma (CrossBar)** at login. Rollback:
`crossbar-disable`.

| Piece | Location |
|---|---|
| End-user install docs | [`README.md`](README.md) |
| Enable / disable / session | [`packaging/bin/`](packaging/bin/), [`packaging/sessions/`](packaging/sessions/) |
| Ubuntu `.deb` builder | [`packaging/scripts/build-deb.sh`](packaging/scripts/build-deb.sh) |
| Arch PKGBUILD stub | [`packaging/arch/PKGBUILD`](packaging/arch/PKGBUILD) |
| CI build | [`.github/workflows/ci.yml`](.github/workflows/ci.yml) |
| CI release → GitHub Release | [`.github/workflows/release-ubuntu.yml`](.github/workflows/release-ubuntu.yml) |

Do **not** ship one binary for all distros. Link against that distro’s Qt/KF/Plasma.

### Install tracks

| Track | Audience | How KWin is selected |
|---|---|---|
| **Package (parallel) + session** | Daily driver (default) | `/opt` + enable drop-in or SDDM session; stock KWin kept |
| **Package (replace)** | Not implemented | Would `Conflicts:` stock `kwin` — avoid unless someone asks |
| **Overlay / drop-in** | Devs / try-out | PATH-only systemd drop-in at a build tree; fragile across updates |

## CI matrix

**Shipped now**

```text
Plasma 6.7.x
  └─ ubuntu:26.10  + kwin v6.7.5  → .deb (GitHub Release on tag cb-*)
```

**Stubs / docs only**

```text
  ├─ arch (PKGBUILD)     → makepkg
  ├─ fedora              → COPR later
  └─ invent-kde-ci       → optional signal, not a ship channel
```

Tag format: `cb-0.1.0` (see `packaging/VERSION`). Each job: install distro
build-deps → cmake/ninja with prefix `/opt/crossbar` →
`build-deb.sh` → upload.

## TODO: maintainer update pipeline

Goal: when upstream / distro KWin moves, KWin CrossBar follows without
a manual fire drill.

Planned loop (not built yet):

1. **Track** — watch invent `plasma/kwin` tags (and/or Ubuntu `kwin`
   package versions for the matrix cells we ship).
2. **Rebase** — automatically rebase `crossbar` onto the new
   upstream tag/commit.
3. **Conflicts** — agentically resolve rebase conflicts; human only if the
   agent cannot.
4. **Build** — CI compiles (+ packages `.deb`) on the rebased branch.
5. **Verify / test** — smoke the column layout before publish (see below).
6. **Publish** — tag `cb-*` / upload Release (or rebuild PPA/COPR) only on green.

Until this exists, updates are manual: rebase → fix → build → smoke → tag.

### TODO: feature verification (not the DESTDIR install smoke)

Full write-up: [`docs/VERIFICATION_PLAN.md`](docs/VERIFICATION_PLAN.md).

Prove CrossBar **behavior** after rebase/build. CrossBar Pager is **out of
scope for CI** (manual/optional later). Install-layout smoke in `ci.yml`
stays separate.

**Canonical fixture layout: `1-2-2-1`**

```text
col0    col1    col2    col3
 [A]     [B]     [D]     [F]
         [C]*    [E]
```

- Heights: `{1, 2, 2, 1}` (6 desktops total).
- Homes: `{0, 1, 0, 0}` — col1 home is the **lower** desktop (one above);
  col2 home is the **upper** desktop (one below). `*` = home in sketch
  for col1; col2 home is the top cell.
- Color each virtual desktop (unique wallpaper / solid color / labeled
  window) so switch tests can assert the right desktop by color, not only
  by D-Bus id.

**Layer A: C++ autotests (CI)**

[`autotests/integration/crossbar_column_layout_test.cpp`](autotests/integration/crossbar_column_layout_test.cpp)
(`testCrossbarColumnLayout`): apply `1-2-2-1` + homes; assert
`columnRows` / navigation / colored windows / clear. CI reconfigures with
`BUILD_TESTING=ON`, builds **only** that binary, runs it — no pager, no
full Plasma session.

**Layer B: D-Bus smoke script (live / agent)**

[`packaging/scripts/smoke-crossbar-dbus.sh`](packaging/scripts/smoke-crossbar-dbus.sh):
on a live CrossBar session, `setColumnLayout` for `1-2-2-1` + homes, read
back, switch walk, restore afterward (`KEEP_LAYOUT=1` to keep).

**Layer C: Visual publish gate (before `cb-*`)**

Checklist: [`packaging/scripts/verify-crossbar-visual.sh`](packaging/scripts/verify-crossbar-visual.sh).

1. Apply `1-2-2-1` in Virtual Desktops KCM; set the colored desktops.
2. Walk columns/rows (keyboard); confirm color matches expected desktop.
3. Especially: enter col1 → lower (home) color; enter col2 → upper (home)
   color; up from col1 home → upper of col1; down from col2 home → lower
   of col2.
4. Screenshots optional for the agent log; pager not required.

### How users learn about updates (today vs later)

| Channel | What users see | Auto with stock `apt upgrade`? |
|---|---|---|
| **GitHub Releases** (current) | New `cb-*` assets; Watch → Releases on the fork | **No** — they re-download / reinstall the `.deb` |
| **Launchpad PPA / COPR** (TODO) | `crossbar-kwin` appears in normal upgrade | **Yes**, if they added the repo — but only after *we* publish a new build |
| **Replace-stock package** (not chosen) | Our package *is* `kwin-wayland` | Apt upgrades “kwin” into our build when we publish |

**Important:** Ubuntu updating archive `kwin-wayland` does **not** rebuild
or replace `/opt/crossbar`. Apt has no hook that means “stock
KWin moved → compile this fork.” The closest real patterns are:

1. **Ship through a PPA** and rebuild/publish when Plasma/KWin in that
   series moves (optionally tight `Depends: kwin-wayland (= …)` /
   `Breaks` so apt won’t leave a skew that we don’t support).
2. **Document** that after a Plasma point release they should install the
   matching `cb-*` build (GitHub Releases flow).
3. **Notify** (optional): release atom / Watch releases / Discover if we
   ever ship a Plasma notifier — still not triggered by archive kwin.

So: users know via **our** release channel (GitHub today, apt repo later),
not via the archive KWin upgrade itself. Coupling “archive kwin upgraded
→ our package upgrades” only happens once we publish into an apt source
they already have enabled.

## Invent vs Ubuntu: what “build against” means

### What a chroot (or container) is

A **chroot** / **build container** is a mini copy of a distro’s userspace
(e.g. Ubuntu 26.10) used only to compile. Inside it, `apt install
qt6-base-dev kwin-dev …` gives you **exactly the library versions that
distro ships**. The binary you produce is linked against *those* `.so`
names/versions — so it matches what Kubuntu/Ubuntu Plasma users already
have installed.

GitHub Actions `runs-on` + `container: ubuntu:26.10` is the same idea.

### Why not “just build like invent.kde.org”?

**Invent** = KDE’s GitLab CI. It builds KWin against **KDE’s** pinned
tooling/images (their Qt/KF combo, their cmake flags). That answers:

> “Does our patch still compile in upstream KDE’s world?”

It does **not** automatically answer:

> “Can a Kubuntu user `apt install` our package and load our `libkwin`
> next to their Ubuntu Qt 6.11 / KF 6.29?”

Your users’ computers have **Ubuntu’s** packages, not invent’s image.
A binary built on invent may:

- link against different Qt/KF minors than Ubuntu  
- miss Ubuntu-specific packaging patches  
- not be a `.deb` at all  

So invent-green is useful; **it is not a substitute** for an Ubuntu
package build if you ship to Ubuntu/Kubuntu.

You can (and often should) run **both**:

| CI track | Builds with | Proves | Ships to users? |
|---|---|---|---|
| Ubuntu 26.10 container | Ubuntu archive deps | Matches Kubuntu/Ubuntu Plasma 6.7 on that release | **Yes → `.deb`** |
| Invent / KDE-like | KDE CI pins | Patch still applies upstream-style | No (signal only), unless you also package |
| Fedora container | Fedora archive | Matches Fedora Plasma users | **Yes → `.rpm`/COPR** |
| Arch | Arch repos | Matches Arch users | **Yes → AUR/PKGBUILD** |

You are not forced to choose invent *or* Ubuntu. For **shipping**, the
distro track that matches the user matters. Invent is optional insurance
for rebase/upstream.

## Comprehensive build-target matrix

Think in rows of **who installs what libs**, not “Plasma version” alone.

| Target ID | Who it’s for | Dep source | Plasma/KWin train (example) | Artifact | Why this row exists | Priority |
|---|---|---|---|---|---|---|
| `ubuntu-2610-plasma67` | Kubuntu / Ubuntu+Plasma on 26.10 | Ubuntu 26.10 apt | 6.7.5 (as Ubuntu packages it) | `.deb` / PPA | **Your machine & likely first users**; same archive as Kubuntu | **P0 — ship** |
| `ubuntu-LTS-plasmaXX` | Kubuntu LTS users | That Ubuntu LTS apt | Whatever LTS ships | `.deb` / PPA | LTS stays around for years; versions often **behind** 26.10 | P1 if you support LTS |
| `neon-XYZ` | KDE Neon users | Neon repos (Ubuntu LTS base + newer Plasma) | Often **newer** than Ubuntu | Neon-oriented `.deb` | Neon ≠ Ubuntu Plasma version; separate if you care | P2 / skip at first |
| `fedora-XX-plasma67` | Fedora KDE Spin | Fedora dnf | 6.7.x as Fedora ships | `.rpm` / COPR | Different libc/Qt packaging than Ubuntu | P1 if you want Fedora |
| `arch-plasma67` | Arch / Endeavour / Cachy (KDE) | Arch repos (rolling) | Moves fast | AUR PKGBUILD (± binary repo) | Users often build locally; ABI moves often | P1 as PKGBUILD |
| `opensuse-leap/tumbleweed` | openSUSE KDE | OBS/zypper | Per product | `.rpm` / OBS | Another major KDE distro | P2 |
| `invent-kde-ci` | Maintainers / upstream path | KDE CI image/pins | Matches invent’s kwin job | build log / optional artifacts | “Still builds like KDE” — **not** a user install channel | **P0 as check**, not as ship |
| `nix` (optional) | Advanced users | Nixpkgs flake pins | Locked inputs | Nix package | Hermetic; steep for Plasma session | P3 |

**Rules of thumb**

- Ship **P0 distro row(s)** first (for you: Ubuntu 26.10).  
- Add Fedora/Arch when you have users there.  
- Keep **invent** as a non-shipping gate if you like.  
- Neon only if someone asks — easy to confuse with “Ubuntu.”  

**Kubuntu:** use the `ubuntu-*-plasma*` row for the same version. Do not
duplicate a “kubuntu-only” build unless packaging diverges.

## Publishing (gap 7) — how hard, who polices you, abandonware

### Setup difficulty

Mostly **registration + CLI**, not a bureaucracy:

1. Create Launchpad / COPR / AUR account (minutes).  
2. Generate a GPG key; upload public key where the service asks.  
3. Create a PPA/COPR project; put credentials in GitHub Actions secrets.  
4. Teach CI to `dput` / `copr build` / commit PKGBUILD.

That’s **an afternoon** the first time if packaging recipes already exist;
longer if you’re learning Debian packaging from zero.

Nobody from Ubuntu/KDE “rigorously reviews” every PPA upload. Trust is:

- users trusting **your** key and repo  
- host ToS (malware, dmca)  
- optional: distro “trusted COPR” culture, not a formal audit of your KWin  

### “Keeping publish rights safe”

Means **you** don’t leak the private signing key / GitHub secret that can
upload packages as you. If that leaks, someone can ship a trojaned
`kwin_wayland` under your name. Rotate keys if exposed; use Actions
secrets, not keys in the git repo.

It does **not** mean a committee checks that you rebase every month.

### If this becomes abandonware in 2 years

Typical outcome (same as old KWinFT COPRs):

- Repo/PPA goes stale; `apt update` may still show old packages.  
- Users’ Plasma moves on; your KWin **stops starting** or misbehaves.  
- Escape: install stock `kwin` again / pick stock Plasma session / remove PPA.  
- No automatic “Ubuntu takes over your project.”  

Document EOL and the rollback path. Session-picker installs fail softer
than hard `Conflicts: kwin` replace.

**Automate rebase + build + publish:** you’re in good shape for *cadence*,
still own *correctness* (bad merge → bad session).

## How other compositor replacements select what runs (gap 8)

| Project type | Example | How users get it | Login / rollback |
|---|---|---|---|
| **Separate compositor session** | Hyprland, Sway, Niri | Distro package; own `*.desktop` session | SDDM: pick Hyprland vs Plasma vs GNOME — **stock DE untouched** |
| **Drop-in KWin replace** | KWinFT / Theseus’ Ship | Package `Provides/Conflicts: kwin` | Same “Plasma” session; rollback = reinstall stock `kwin` |
| **Dev PATH overlay** | This machine’s systemd drop-in | Not really “distributed” | Remove drop-in |
| **Shell extension / script** | PaperWM, Krohnkite | Extension store / script | Disable extension; compositor unchanged |

**Hyprland-style:** session list entry — closest to “pick at login.”  
**KWinFT-style:** replace KWin inside Plasma — what a simple
`Conflicts: kwin` package does.  
**Our recommendation for safer public UX:** Hyprland-like *idea* but still
Plasma: second session entry that runs **our** KWin, stock session keeps
**vanilla** KWin (parallel install). Extra work is packaging layout + one
session file, not a new desktop.

## Pager

Bundled in this repo under `plasmoids/com.michaelrooplall.crossbar.pager/`
(plugin Id `com.michaelrooplall.crossbar.pager`) and copied into the `.deb`
under `/opt/crossbar` (symlinked into Plasma’s plasmoid path). Users add it
to a panel if they want it; it is not auto-pinned.

## Post-release (after first `cb-*`)

- **Hotkey for resetting the spine** — KWin global shortcut that resets
  `columnRows` to each column’s home (not pager settings). Optional pager
  button can call the same action later.
- Maintainer rebase / watch pipeline (see TODO above).
- Launchpad PPA / COPR for `apt upgrade` updates.
- Optional nested-Plasma screenshot CI.

## Non-goals (for now)

- One AppImage/Flatpak for KWin (wrong layer).
- Supporting every distro with one artifact.
- Claiming invent-green means Ubuntu-green without a distro build job.
