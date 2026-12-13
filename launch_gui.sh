#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
URL="http://127.0.0.1:5000/splash"
export ROCKY_SHIELD_SKIP_AUTH="${ROCKY_SHIELD_SKIP_AUTH:-1}"
cd "$SCRIPT_DIR/dashboard"
if [ -x "$SCRIPT_DIR/venv/bin/python" ]; then
  PY="$SCRIPT_DIR/venv/bin/python"
else
  PY="python3"
fi
# Start server
"$PY" app.py &
SRV_PID=$!
cleanup() {
  kill "$SRV_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM
# Wait for port
for i in {1..60}; do
  if curl -s -o /dev/null "http://127.0.0.1:5000/splash" 2>/dev/null; then
    break
  fi
  sleep 0.25
done
# Open browser
if command -v xdg-open >/dev/null 2>&1; then
  xdg-open "$URL" >/dev/null 2>&1 || true
fi
wait "$SRV_PID"
