#!/usr/bin/env bash
# Layer C: Visual publish gate checklist (human or agent-assisted).
# Prints steps for fixture 1-2-2-1. Does not automate Plasma UI.
set -euo pipefail

cat <<'EOF'
== CrossBar visual gate (fixture 1-2-2-1) ==

Layout (homes {0,1,0,0}):
  col0   col1   col2   col3
   [A]    [B]    [D]    [F]
          [C]*   [E]
  * = col1 home (lower). col2 home = [D] (upper).

Colors (assign unique wallpaper / solid / labeled window per desktop):
  A=red  B=green  C=blue  D=cyan  E=magenta  F=yellow

Checklist (mark each):
  [ ] 1. System Settings → Virtual Desktops → apply heights 1-2-2-1, homes 0-1-0-0
  [ ] 2. Color each of the six desktops
  [ ] 3. From A, right → land on C (blue / col1 home)
  [ ] 4. Up → B (green); down → C (blue)
  [ ] 5. From B or C, right → D (cyan / col2 home)
  [ ] 6. Down → E (magenta); up → D (cyan)
  [ ] 7. From D or E, right → F (yellow)
  [ ] 8. From D, left → remembered row in col1 (B if last left on B)
  [ ] 9. Optional screenshots for the release log
  [ ] 10. CrossBar Pager not required for this gate

When all checked, Layer C is green for tagging cb-*.

Optional D-Bus assist (leaves layout applied):
  KEEP_LAYOUT=1 packaging/scripts/smoke-crossbar-dbus.sh
EOF
