#!/usr/bin/env bash
# Apply power-off halt + background-mode sleep to rockyshield.sh
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SH="$ROOT_DIR/rockyshield.sh"
[ -f "$SH" ] || { echo "rockyshield.sh not found"; exit 1; }
cp "$SH" "$SH.bak.$(date +%s)"
python3 - "$SH" <<'PY2'
from pathlib import Path
import sys
p = Path(sys.argv[1])
sh = p.read_text()
needle = '  pkill -f "shield.*monitor" 2>/dev/null || true'
extra = needle + '\n  pkill -f "monitor.sh" 2>/dev/null || true\n  pkill -f "rocky-shield" 2>/dev/null || true\n  bash "$(dirname "$0")/scripts/halt_shield_agents.sh" 2>/dev/null || true'
if 'halt_shield_agents' not in sh and needle in sh:
    sh = sh.replace(needle, extra, 1)
    print('stop_monitor strengthened')
else:
    print('stop_monitor already patched or pattern missing')
if 'background.mode' not in sh:
    sh = sh.replace('        sleep 30', '        if [ -f "$SHIELD_DIR/background.mode" ]; then sleep 90; else sleep 30; fi', 1)
    print('background sleep installed')
else:
    print('background sleep already present')
p.write_text(sh)
print('done')
PY2
