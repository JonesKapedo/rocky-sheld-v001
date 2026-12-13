#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ROCKY_SHIELD_SKIP_AUTH="${ROCKY_SHIELD_SKIP_AUTH:-1}"
URL="http://127.0.0.1:5000/splash"

# Kill anything holding port 5000 (stale Flask/dev server from previous runs)
if command -v lsof >/dev/null 2>&1; then
  for pid in $(lsof -tiTCP:5000 -sTCP:LISTEN 2>/dev/null || true); do
    kill -9 "$pid" 2>/dev/null || true
  done
fi
# Best-effort: any dashboard/app.py processes from this repo tree
pkill -9 -f "${SCRIPT_DIR}/dashboard/app.py" 2>/dev/null || true

# pick browser for app window
if command -v /snap/bin/chromium >/dev/null 2>&1; then
  BROWSER="/snap/bin/chromium"
elif command -v chromium >/dev/null 2>&1; then
  BROWSER="chromium"
elif command -v chromium-browser >/dev/null 2>&1; then
  BROWSER="chromium-browser"
elif command -v google-chrome >/dev/null 2>&1; then
  BROWSER="google-chrome"
elif command -v google-chrome-stable >/dev/null 2>&1; then
  BROWSER="google-chrome-stable"
else
  BROWSER=""
fi

cd "$SCRIPT_DIR/dashboard"
if [ -x "$SCRIPT_DIR/venv/bin/python" ]; then
  PY="$SCRIPT_DIR/venv/bin/python"
else
  PY="python3"
fi

"$PY" app.py &
SRV_PID=$!

cleanup() {
  kill "$SRV_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

for i in {1..80}; do
  if curl -s -o /dev/null "$URL" 2>/dev/null; then
    break
  fi
  sleep 0.25
done

if [ -n "$BROWSER" ]; then
  # Chromium/Chrome app mode
  "$BROWSER" --app="$URL" --class=RockyShield --name="Rocky Shield" >/dev/null 2>&1 &
  BW_PID=$!
  wait "$SRV_PID"
else
  # fallback
  if command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$URL" >/dev/null 2>&1 || true
  fi
  wait "$SRV_PID"
fi
