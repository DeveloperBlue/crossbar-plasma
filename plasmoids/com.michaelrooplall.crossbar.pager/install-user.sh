#!/usr/bin/env bash
# Install CrossBar Pager into the user plasmoid path (dev / source builds).
# Package installs place the same files under /opt/crossbar via build-deb.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_ID="com.michaelrooplall.crossbar.pager"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/${PLUGIN_ID}"
# Remove legacy ids if present
rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/com.mike.independentcolumns.pager"
rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/com.crossbar.pager"
rm -rf "$DEST"
mkdir -p "$DEST"
cp -a "$ROOT/contents" "$DEST/"
cp -a "$ROOT/metadata.json" "$DEST/"
echo "Installed to $DEST"

# Point existing panel widgets at the new id so they don't show as "Unknown".
APPLETSRC="${XDG_CONFIG_HOME:-$HOME/.config}/plasma-org.kde.plasma.desktop-appletsrc"
if [[ -f "$APPLETSRC" ]] && grep -qE '^plugin=com\.(mike\.independentcolumns|crossbar)\.pager$' "$APPLETSRC"; then
  sed -i -E "s/^plugin=com\.(mike\.independentcolumns|crossbar)\.pager$/plugin=${PLUGIN_ID}/" "$APPLETSRC"
  echo "Migrated existing panel widgets to $PLUGIN_ID."
  echo "Restart plasmashell to apply: systemctl --user restart plasma-plasmashell.service"
fi
echo "Add to panel: right-click panel → Add or Manage Widgets → CrossBar Pager"
echo "Remove the stock Pager if you do not want both."
echo "If it does not appear, run: plasmashell --replace &"
