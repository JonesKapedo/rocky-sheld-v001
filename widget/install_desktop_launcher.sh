#!/usr/bin/env bash
# Install autostart + app menu entry for standalone desktop Y-widget popup.
set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_DIR="${HOME}/.local/share/applications"
AUTOSTART="${HOME}/.config/autostart"
mkdir -p "$APP_DIR" "$AUTOSTART"
chmod +x "$SCRIPT_DIR/run_desktop_widget.sh" "$SCRIPT_DIR/desktop_widget.py" 2>/dev/null || true

RUNNER="$SCRIPT_DIR/run_desktop_widget.sh"

cat > "$APP_DIR/rocky-shield-widget.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Rocky Shield Widget
Comment=Always-on-top Y-core popup (Quick Scan, Autokill, Monitor, Health)
Exec=$RUNNER
Icon=security-high
Terminal=false
Categories=System;Security;
StartupNotify=false
EOF

# Optional autostart on login
cat > "$AUTOSTART/rocky-shield-widget.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Rocky Shield Widget
Comment=Start Rocky Shield desktop popup on login
Exec=$RUNNER
Icon=security-high
Terminal=false
X-GNOME-Autostart-enabled=true
EOF

chmod +x "$APP_DIR/rocky-shield-widget.desktop"
echo "Installed app menu: $APP_DIR/rocky-shield-widget.desktop"
echo "Installed autostart: $AUTOSTART/rocky-shield-widget.desktop"
echo ""
echo "Launch now:"
echo "  bash $RUNNER"
echo ""
echo "If tkinter is missing: sudo apt install python3-tk"
echo "Disable autostart: rm $AUTOSTART/rocky-shield-widget.desktop"
