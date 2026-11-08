#!/usr/bin/env bash
# Install or update the "Maprisma Icons" panel widget for this user (no root):
#   ~/.local/share/plasma/plasmoids/com.maprisma.panel
# Add it once: right-click the panel → Add Widgets… → "Maprisma Icons".
set -euo pipefail
cd "$(dirname "$0")"
if kpackagetool6 -t Plasma/Applet -s com.maprisma.panel >/dev/null 2>&1; then
  kpackagetool6 -t Plasma/Applet -u package
else
  kpackagetool6 -t Plasma/Applet -i package
fi
install -Dm755 tools/maprisma-panel-color "$HOME/.local/bin/maprisma-panel-color"
echo "Installed. Plasma loads the new version after: systemctl --user restart plasma-plasmashell"
