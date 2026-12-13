#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR/dashboard"
export ROCKY_SHIELD_SKIP_AUTH="${ROCKY_SHIELD_SKIP_AUTH:-1}"
if [ -x "$SCRIPT_DIR/venv/bin/python" ]; then
  PY="$SCRIPT_DIR/venv/bin/python"
else
  PY="python3"
fi
exec "$PY" wsgi_v5.py
