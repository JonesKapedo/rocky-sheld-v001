#!/usr/bin/env bash
# Ubuntu / WSL / Linux desktop entry for the Y-widget page
set -e
APP_DIR="${HOME}/.local/share/applications"
mkdir -p "$APP_DIR"
PORT="${PORT:-5000}"

cat > "$APP_DIR/rocky-shield-widget.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Rocky Shield Widget
Comment=Y-core control widget (Quick Scan, Autokill, Monitor, Health)
Exec=xdg-open http://127.0.0.1:${PORT}/widget
Icon=security-high
Terminal=false
Categories=System;Security;
EOF

chmod +x "$APP_DIR/rocky-shield-widget.desktop"
echo "Installed: $APP_DIR/rocky-shield-widget.desktop"
echo "Start the GUI first: bash run_gui.sh"
echo "Then open ‘Rocky Shield Widget’ from your app menu, or visit:"
echo "  http://127.0.0.1:${PORT}/widget"
