#!/usr/bin/env bash
set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/.." && pwd)"
PY=""
for cand in "$HOME/.rocky-shield/venv/bin/python" "$REPO/venv/bin/python" "$(command -v python3)" "$(command -v python)"; do
  if [ -n "$cand" ] && [ -x "$cand" ]; then PY="$cand"; break; fi
done
[ -z "$PY" ] && { echo "No python found."; exit 1; }
if [ -z "${DISPLAY}${WAYLAND_DISPLAY}" ]; then
  echo "No graphical display. Termux users: bash widget/install_termux_widget.sh"
  exit 1
fi
if ! "$PY" -c "import webview" 2>/dev/null; then
  echo "Installing pywebview for frameless always-on-top popup…"
  "$PY" -m pip install --user -q pywebview 2>/dev/null || \
    echo "Note: will fall back to Chromium --app if available."
fi
exec "$PY" "$SCRIPT_DIR/desktop_widget.py"
