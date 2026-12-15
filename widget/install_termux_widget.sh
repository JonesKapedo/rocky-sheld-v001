#!/usr/bin/env bash
# Install Rocky Shield shortcuts for Termux:Widget
set -e
DEST="${HOME}/.shortcuts"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$DEST"

for f in \
  "RS-Quick-Scan" \
  "RS-Autokill-Toggle" \
  "RS-Monitor-Toggle" \
  "RS-System-Health"
do
  src="$SCRIPT_DIR/$f"
  if [ -f "$src" ]; then
    cp "$src" "$DEST/$f"
    chmod +x "$DEST/$f"
    echo "Installed ~/.shortcuts/$f"
  fi
done

chmod -R 700 "$DEST" 2>/dev/null || true
echo ""
echo "Done. Add Termux:Widget to your home screen and refresh."
echo "Install Termux:Widget from F-Droid (same store as Termux)."
