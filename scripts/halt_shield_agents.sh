#!/usr/bin/env bash
# Halt Rocky Shield background agents (called on power-off)
set -euo pipefail
SHIELD_DIR="${SHIELD_DIR:-$HOME/.rocky-shield}"
MON_PID_FILE="$SHIELD_DIR/monitor.pid"
WATCHDOG_PID_FILE="$SHIELD_DIR/watchdog.pid"
if [ -f "$MON_PID_FILE" ]; then
  kill "$(cat "$MON_PID_FILE")" 2>/dev/null || kill -9 "$(cat "$MON_PID_FILE")" 2>/dev/null || true
  rm -f "$MON_PID_FILE"
fi
if [ -f "$WATCHDOG_PID_FILE" ]; then
  kill "$(cat "$WATCHDOG_PID_FILE")" 2>/dev/null || kill -9 "$(cat "$WATCHDOG_PID_FILE")" 2>/dev/null || true
  rm -f "$WATCHDOG_PID_FILE"
fi
pkill -f "monitor.sh" 2>/dev/null || true
pkill -f "rocky-shield" 2>/dev/null || true
echo "Shield agents halted"
