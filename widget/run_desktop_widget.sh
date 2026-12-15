#!/usr/bin/env bash
# Launch standalone Rocky Shield desktop popup (always-on-top).
# Does not open the full dashboard.
set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/.." && pwd)"

# Prefer venv python if present
PY=""
for cand in \
  "$HOME/.rocky-shield/venv/bin/python" \
  "$REPO/venv/bin/python" \
  "$(command -v python3)" \
  "$(command -v python)"
do
  if [ -n "$cand" ] && [ -x "$cand" ]; then PY="$cand"; break; fi
done

if [ -z "$PY" ]; then
  echo "No python found."
  exit 1
fi

# tkinter check
if ! "$PY" -c "import tkinter" 2>/dev/null; then
  echo "tkinter missing."
  echo "  Ubuntu/Debian/WSL:  sudo apt install python3-tk"
  echo "  Fedora:             sudo dnf install python3-tkinter"
  exit 1
fi

# DISPLAY required for desktop popup
if [ -z "${DISPLAY}${WAYLAND_DISPLAY}" ]; then
  echo "No graphical display (DISPLAY/WAYLAND_DISPLAY empty)."
  echo "  Ubuntu desktop: run from a terminal on the desktop session."
  echo "  WSL2: use WSLg (Windows 11) or an X server."
  echo "  Termux: use Termux:Widget instead — bash widget/install_termux_widget.sh"
  exit 1
fi

exec "$PY" "$SCRIPT_DIR/desktop_widget.py"
