#!/usr/bin/env bash
# ROCKY SHIELD — Monitor launcher
# Prefers native Python realtime agent (psutil + watchdog); falls back to bash loop.

SHIELD_DIR="${SHIELD_DIR:-$HOME/.rocky-shield}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Resolve agent path (installed copy or repo copy)
AGENT=""
for cand in \
  "$SHIELD_DIR/agent/realtime_agent.py" \
  "$SCRIPT_DIR/agent/realtime_agent.py" \
  "$SCRIPT_DIR/../agent/realtime_agent.py"
do
  if [ -f "$cand" ]; then AGENT="$cand"; break; fi
done

if [ -n "$AGENT" ]; then
  if command -v python3 >/dev/null 2>&1; then
    PY=python3
  elif command -v python >/dev/null 2>&1; then
    PY=python
  else
    PY=""
  fi
  if [ -n "$PY" ]; then
    # Prefer Python agent
    export SHIELD_DIR
    export ROCKY_SHIELD_INTERVAL="${ROCKY_SHIELD_INTERVAL:-3}"
    exec "$PY" "$AGENT"
  fi
fi

# ────────── Bash fallback (legacy) ──────────
OS_TYPE="linux"
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) OS_TYPE="windows" ;;
  Darwin*)               OS_TYPE="macos"   ;;
esac
IS_TERMUX=false
[ -d "/data/data/com.termux" ] && IS_TERMUX=true

LOG_FILE="$SHIELD_DIR/logs/realtime.log"
KILL_LOG="$SHIELD_DIR/logs/kills.log"
ALERT_LOG="$SHIELD_DIR/logs/alerts.log"
THREAT_JSONL="$SHIELD_DIR/logs/threats.jsonl"
PID_FILE="$SHIELD_DIR/monitor.pid"
AUTO_KILL_FILE="$SHIELD_DIR/autokill.enabled"
AUTH_LIST="$SHIELD_DIR/authorized.list"
STATE_DIR="$SHIELD_DIR/state"
CHECK_INTERVAL="${ROCKY_SHIELD_INTERVAL:-5}"

mkdir -p "$SHIELD_DIR/logs" "$SHIELD_DIR/quarantine" "$STATE_DIR"
AUTO_KILL=false
[ -f "$AUTO_KILL_FILE" ] && AUTO_KILL=true
echo $$ > "$PID_FILE"

json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"; }
emit_event() {
  local sev="$1" action="$2" cat="$3" summary="$4" pid="${5:-}" name="${6:-}"
  local ts; ts="$(date -Iseconds 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S')"
  printf '{"ts":"%s","severity":"%s","action":"%s","category":"%s","summary":"%s","pid":"%s","name":"%s","source":"bash-monitor"}\n' \
    "$ts" "$sev" "$action" "$cat" "$(json_escape "$summary")" "$pid" "$(json_escape "$name")" >> "$THREAT_JSONL"
}
is_authorized() {
  local name="$1"; [ -f "$AUTH_LIST" ] || return 1
  grep -qiE "(^|[[:space:]])${name}($|[[:space:]])" "$AUTH_LIST" 2>/dev/null
}
list_processes() {
  if [ "$OS_TYPE" = "windows" ]; then
    tasklist /FO CSV /NH 2>/dev/null | awk -F'","' '{gsub(/"/,""); print $2, $1, $1}'
  else
    ps -eo pid,comm,args --no-headers 2>/dev/null
  fi
}
do_kill() {
  local pid="$1"
  if [ "$OS_TYPE" = "windows" ]; then taskkill /PID "$pid" /F 2>/dev/null
  else kill -TERM "$pid" 2>/dev/null; sleep 0.4; kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null; fi
}
kill_it() {
  local pid="$1" name="$2" reason="$3" severity="${4:-high}"
  [ -z "$pid" ] && return; [ "$pid" = "$$" ] && return; [ "$pid" = "1" ] && return
  is_authorized "$name" && return
  if [ "$AUTO_KILL" = true ]; then
    do_kill "$pid"
    log "KILLED $pid ($name) — $reason"
    echo "[$(date '+%H:%M:%S')] KILLED $pid ($name) — $reason" >> "$KILL_LOG"
    echo "[$(date '+%H:%M:%S')] [ALERT] Eliminated $name ($pid): $reason" >> "$ALERT_LOG"
    emit_event "$severity" "killed" "process" "$reason" "$pid" "$name"
  else
    log "DETECT $pid ($name) — $reason"
    emit_event "$severity" "detected" "process" "$reason" "$pid" "$name"
  fi
}

SUSPICIOUS='xmrig|minerd|meterpreter|mimikatz|msfconsole|sqlmap|hydra|nmap|nc\.exe|ncat|netcat|kdevtmpfsi|kinsing'
REVERSE='/dev/tcp|bash -i|nc -e|ncat -e'
log "Bash monitor fallback started (PID $$, interval ${CHECK_INTERVAL}s)"
emit_event "info" "started" "system" "Bash monitor online (Python agent unavailable)"

while true; do
  sleep "$CHECK_INTERVAL"
  AUTO_KILL=false; [ -f "$AUTO_KILL_FILE" ] && AUTO_KILL=true
  list_processes | grep -iE "$SUSPICIOUS" | while read -r pid comm args; do kill_it "$pid" "$comm" "Malicious tool" high; done
  if [ "$OS_TYPE" != "windows" ]; then
    list_processes | grep -iE "$REVERSE" | while read -r pid comm args; do kill_it "$pid" "$comm" "Reverse shell" critical; done
  fi
done
