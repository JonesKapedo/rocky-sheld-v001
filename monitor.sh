#!/usr/bin/env bash
# ROCKY SHIELD — Monitor launcher
# Prefers native Python realtime agent from dedicated venv (PEP 668 safe).
# Falls back to bash loop if Python agent cannot run.

SHIELD_DIR="${SHIELD_DIR:-$HOME/.rocky-shield}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VENV_DIR="$SHIELD_DIR/venv"

# Resolve agent path
AGENT=""
for cand in \
  "$SHIELD_DIR/agent/realtime_agent.py" \
  "$SCRIPT_DIR/agent/realtime_agent.py" \
  "$SCRIPT_DIR/../agent/realtime_agent.py"
do
  if [ -f "$cand" ]; then AGENT="$cand"; break; fi
done

# Prefer venv Python (avoids externally-managed-environment / missing deps)
resolve_py() {
  if [ -x "$VENV_DIR/bin/python" ]; then echo "$VENV_DIR/bin/python"; return; fi
  if [ -x "$VENV_DIR/Scripts/python.exe" ]; then echo "$VENV_DIR/Scripts/python.exe"; return; fi
  # Repo venv (dashboard)
  if [ -x "$SCRIPT_DIR/../venv/bin/python" ]; then echo "$SCRIPT_DIR/../venv/bin/python"; return; fi
  if [ -x "$SCRIPT_DIR/venv/bin/python" ]; then echo "$SCRIPT_DIR/venv/bin/python"; return; fi
  if command -v python3 >/dev/null 2>&1; then echo "python3"; return; fi
  if command -v python >/dev/null 2>&1; then echo "python"; return; fi
  echo ""
}

if [ -n "$AGENT" ]; then
  PY="$(resolve_py)"
  if [ -n "$PY" ]; then
    # Quick check that psutil imports; if not, try one venv repair then bash fallback
    if ! "$PY" -c "import psutil" 2>/dev/null; then
      if [ -x "$VENV_DIR/bin/python" ] || [ -x "$VENV_DIR/Scripts/python.exe" ]; then
        "$PY" -m pip install -q psutil watchdog 2>/dev/null || true
      elif command -v python3 >/dev/null 2>&1; then
        # Create venv on the fly if missing
        python3 -m venv "$VENV_DIR" 2>/dev/null || true
        if [ -x "$VENV_DIR/bin/python" ]; then
          PY="$VENV_DIR/bin/python"
          "$PY" -m pip install -q psutil watchdog 2>/dev/null || true
        fi
      fi
    fi
    if "$PY" -c "import psutil" 2>/dev/null; then
      export SHIELD_DIR
      export ROCKY_SHIELD_INTERVAL="${ROCKY_SHIELD_INTERVAL:-3}"
      exec "$PY" "$AGENT"
    fi
  fi
fi

# ────────── Bash fallback (legacy) ──────────
OS_TYPE="linux"
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) OS_TYPE="windows" ;;
  Darwin*)               OS_TYPE="macos"   ;;
esac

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
