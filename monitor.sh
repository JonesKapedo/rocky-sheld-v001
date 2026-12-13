#!/usr/bin/env bash
# ROCKY SHIELD v5 — Real-Time Threat Elimination Daemon
# Cross-platform: Linux (Termux & native), Windows (Git Bash)
# Fast loop + structured JSONL events for the dashboard command center.

OS_TYPE="linux"
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) OS_TYPE="windows" ;;
  Darwin*)               OS_TYPE="macos"   ;;
esac
IS_TERMUX=false
[ -d "/data/data/com.termux" ] && IS_TERMUX=true

SHIELD_DIR="${SHIELD_DIR:-$HOME/.rocky-shield}"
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

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g; s/\r//g'
}

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

emit_event() {
  # emit_event severity action category summary [pid] [name]
  local sev="$1" action="$2" cat="$3" summary="$4" pid="${5:-}" name="${6:-}"
  local ts
  ts="$(date -Iseconds 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S')"
  printf '{"ts":"%s","severity":"%s","action":"%s","category":"%s","summary":"%s","pid":"%s","name":"%s","source":"monitor"}\n' \
    "$ts" "$sev" "$action" "$cat" "$(json_escape "$summary")" "$pid" "$(json_escape "$name")" >> "$THREAT_JSONL"
  # keep file bounded
  if [ -f "$THREAT_JSONL" ]; then
    local lines
    lines=$(wc -l < "$THREAT_JSONL" 2>/dev/null || echo 0)
    if [ "$lines" -gt 2000 ] 2>/dev/null; then
      tail -n 1200 "$THREAT_JSONL" > "$THREAT_JSONL.tmp" 2>/dev/null && mv "$THREAT_JSONL.tmp" "$THREAT_JSONL"
    fi
  fi
}

is_authorized() {
  local name="$1"
  [ -z "$name" ] && return 1
  [ -f "$AUTH_LIST" ] || return 1
  grep -qiE "(^|[[:space:]])${name}($|[[:space:]])" "$AUTH_LIST" 2>/dev/null
}

list_processes() {
  if [ "$OS_TYPE" = "windows" ]; then
    tasklist /FO CSV /NH 2>/dev/null | \
      awk -F'","' '{gsub(/"/,""); print $2, $1, $1}' 2>/dev/null
  else
    ps -eo pid,comm,args --no-headers 2>/dev/null
  fi
}

do_kill() {
  local pid="$1"
  if [ "$OS_TYPE" = "windows" ]; then
    taskkill /PID "$pid" /F 2>/dev/null
  else
    kill -TERM "$pid" 2>/dev/null
    sleep 0.4
    kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
  fi
}

send_notification() {
  local title="$1" content="$2"
  if [ "$OS_TYPE" = "windows" ]; then
    powershell.exe -NoProfile -WindowStyle Hidden -Command "
      Add-Type -AssemblyName System.Windows.Forms | Out-Null
      \$n = New-Object System.Windows.Forms.NotifyIcon
      \$n.Icon = [System.Drawing.SystemIcons]::Warning
      \$n.Visible = \$true
      \$n.ShowBalloonTip(8000, '$title', '$content', [System.Windows.Forms.ToolTipIcon]::Warning)
      Start-Sleep -Seconds 2
      \$n.Dispose()
    " 2>/dev/null &
  elif command -v termux-notification &>/dev/null; then
    termux-notification --title "$title" --content "$content" --priority high --id shield-kill
  elif command -v notify-send &>/dev/null; then
    notify-send "$title" "$content" 2>/dev/null &
  fi
}

kill_it() {
  local pid="$1" name="$2" reason="$3" severity="${4:-high}"
  [ -z "$pid" ] && return
  [ "$pid" = "$$" ] && return
  [ "$pid" = "1" ] && return
  [ "$pid" = "$(cat "$PID_FILE" 2>/dev/null)" ] && return
  is_authorized "$name" && {
    log "SKIP authorized: $name ($pid)"
    return
  }

  if [ "$AUTO_KILL" = true ]; then
    do_kill "$pid"
    log "KILLED $pid ($name) — $reason"
    echo "[$(date '+%H:%M:%S')] KILLED $pid ($name) — $reason" >> "$KILL_LOG"
    echo "[$(date '+%H:%M:%S')] [ALERT] Eliminated $name ($pid): $reason" >> "$ALERT_LOG"
    emit_event "$severity" "killed" "process" "$reason" "$pid" "$name"
    send_notification "Rocky Shield" "Eliminated $name (PID $pid)"
  else
    log "DETECT $pid ($name) — $reason (auto-kill off)"
    echo "[$(date '+%H:%M:%S')] [ALERT] Detected $name ($pid): $reason" >> "$ALERT_LOG"
    emit_event "$severity" "detected" "process" "$reason" "$pid" "$name"
  fi
}

list_packages_names() {
  if $IS_TERMUX; then
    dpkg -l 2>/dev/null | grep '^ii' | awk '{print $2}' | sort
  elif [ "$OS_TYPE" = "windows" ]; then
    if command -v winget &>/dev/null; then
      winget list --accept-source-agreements 2>/dev/null | tail -n +4 | awk '{print $1}' | sort
    else
      wmic product get Name /FORMAT:CSV 2>/dev/null | tail -n +2 | awk -F',' '{gsub(/\r/,""); print $2}' | sort
    fi
  else
    command -v dpkg   &>/dev/null && dpkg -l 2>/dev/null | grep '^ii' | awk '{print $2}' | sort && return
    command -v rpm    &>/dev/null && rpm -qa --queryformat '%{NAME}\n' 2>/dev/null | sort && return
    command -v pacman &>/dev/null && pacman -Q 2>/dev/null | awk '{print $1}' | sort
  fi
}

list_listener_ports() {
  if [ "$OS_TYPE" = "windows" ]; then
    netstat -ano 2>/dev/null | awk '/LISTENING/ {
      if ($2 !~ /^127\./ && $2 !~ /^\[::1\]/) print $2
    }' | sort -u
  elif command -v ss &>/dev/null; then
    ss -tlnp 2>/dev/null | awk 'NR>1 {print $4}' | sort -u
  else
    netstat -tlnp 2>/dev/null | awk 'NR>2 {print $4}' | sort -u
  fi
}

pid_for_listener() {
  local addr="$1"
  if [ "$OS_TYPE" = "windows" ]; then
    netstat -ano 2>/dev/null | awk -v a="$addr" '/LISTENING/ && $2==a {print $NF}' | head -1
  elif command -v ss &>/dev/null; then
    ss -tlnp 2>/dev/null | grep -F "$addr" | grep -oP 'pid=\K[0-9]+' | head -1
  fi
}

# Snapshots
list_packages_names > "$STATE_DIR/pkgs.snap" 2>/dev/null || touch "$STATE_DIR/pkgs.snap"
list_listener_ports > "$STATE_DIR/listen.snap" 2>/dev/null || touch "$STATE_DIR/listen.snap"

# Expanded threat signatures
SUSPICIOUS='nc\.exe$|ncat\.exe$|netcat$|nmap\.exe$|hydra$|aircrack|ettercap$|john\.exe$|hashcat\.exe$|sqlmap$|msfconsole$|msfvenom$|xmrig|minerd$|stratum$|slowloris$|hping3$|arpspoof$|dsniff$|reaver$|wifite$|meterpreter|mimikatz|cobaltstrike|sliver|havoc|bloodhound|impacket|proxychains|torrc|cryptonight|kdevtmpfsi|kinsing'
REVERSE='(/dev/tcp|/dev/udp|bash -i|sh -i|python[0-9.]* -c .*socket|perl -e .*socket|ruby -rsocket|nc -e|ncat -e|socat .+exec|php -r .*fsockopen)'
MINER='(xmrig|minerd|stratum\+tcp|cpuminer|ccminer|ethminer|nicehash|kdevtmpfsi|kinsing|nanopool|monero)'

log "Monitor v5 started (PID: $$, OS: $OS_TYPE, interval: ${CHECK_INTERVAL}s, auto-kill: $AUTO_KILL)"
emit_event "info" "started" "system" "Real-time monitor online (interval ${CHECK_INTERVAL}s)"

while true; do
  sleep "$CHECK_INTERVAL"

  AUTO_KILL=false
  [ -f "$AUTO_KILL_FILE" ] && AUTO_KILL=true

  # 1) Packages
  list_packages_names > "$STATE_DIR/pkgs.new" 2>/dev/null || touch "$STATE_DIR/pkgs.new"
  new_pkgs=$(comm -23 "$STATE_DIR/pkgs.new" "$STATE_DIR/pkgs.snap" 2>/dev/null)
  if [ -n "$new_pkgs" ]; then
    echo "$new_pkgs" | while read -r p; do
      [ -z "$p" ] && continue
      log "NEW PACKAGE: $p"
      if echo "$p" | grep -qiE '(hack|exploit|crack|keylogger|backdoor|rootkit|trojan|reverse|payload|miner)'; then
        emit_event "critical" "detected" "package" "Dangerous package: $p"
        echo "[$(date '+%H:%M:%S')] [ALERT] Dangerous package: $p" >> "$ALERT_LOG"
        if [ "$AUTO_KILL" = true ]; then
          if $IS_TERMUX; then
            dpkg --purge "$p" 2>/dev/null && emit_event "critical" "removed" "package" "Purged $p"
          elif [ "$OS_TYPE" = "windows" ]; then
            winget uninstall --name "$p" --silent 2>/dev/null && emit_event "critical" "removed" "package" "Uninstalled $p"
          fi
        fi
        send_notification "Rocky Shield" "Dangerous package: $p"
      fi
    done
  fi
  mv "$STATE_DIR/pkgs.new" "$STATE_DIR/pkgs.snap" 2>/dev/null

  # 2) Malicious tools
  list_processes | grep -iE "$SUSPICIOUS" | while read -r pid comm args; do
    kill_it "$pid" "$comm" "Known malicious / dual-use attack tool" "high"
  done

  # 3) Reverse shells
  if [ "$OS_TYPE" != "windows" ]; then
    list_processes | grep -iE "$REVERSE" | while read -r pid comm args; do
      kill_it "$pid" "$comm" "Reverse shell / remote control pattern" "critical"
    done
  fi

  # 4) Miners
  list_processes | grep -iE "$MINER" | while read -r pid comm args; do
    kill_it "$pid" "$comm" "Crypto miner activity" "critical"
  done

  # 5) New external listeners
  list_listener_ports > "$STATE_DIR/listen.new" 2>/dev/null || touch "$STATE_DIR/listen.new"
  comm -23 "$STATE_DIR/listen.new" "$STATE_DIR/listen.snap" 2>/dev/null | while read -r port; do
    [ -z "$port" ] && continue
    if echo "$port" | grep -qvE '^127\.|^\[::1\]'; then
      log "NEW EXTERNAL LISTENER: $port"
      emit_event "high" "detected" "network" "New external listener $port"
      pid=$(pid_for_listener "$port")
      [ -n "$pid" ] && kill_it "$pid" "listener" "New external listener on $port" "high"
    fi
  done
  mv "$STATE_DIR/listen.new" "$STATE_DIR/listen.snap" 2>/dev/null

  # 6) Suspicious outbound C2 ports
  if [ "$OS_TYPE" = "windows" ]; then
    netstat -ano 2>/dev/null | awk '/ESTABLISHED/ {
      n = split($3, parts, ":")
      remote_port = parts[n] + 0
      if (remote_port == 4444 || remote_port == 5555 || remote_port == 6666 ||
          remote_port == 7777 || remote_port == 8888 || remote_port == 9999 ||
          remote_port == 1337 || remote_port == 31337 ||
          remote_port == 12345 || remote_port == 54321)
        print $NF, $3
    }' | while read -r pid foreign; do
      kill_it "$pid" "c2-connection" "Suspicious outbound $foreign" "critical"
    done
  elif command -v ss &>/dev/null; then
    ss -tnp 2>/dev/null | grep ESTAB | \
      grep -E ':(4444|5555|6666|7777|8888|9999|1337|31337|12345|54321) ' | while read -r line; do
      pid=$(echo "$line" | grep -oP 'pid=\K[0-9]+' | head -1)
      [ -n "$pid" ] && kill_it "$pid" "c2-connection" "Suspicious outbound C2 port" "critical"
    done
  fi

  # 7) Persistence / profile tampering
  if $IS_TERMUX; then
    BOOT_DIR="$HOME/.termux/boot"
    [ -d "$BOOT_DIR" ] && find "$BOOT_DIR" -newer "$PID_FILE" -type f 2>/dev/null | while read -r f; do
      if grep -qiE '(curl.*\|.*bash|wget.*\|.*bash|/dev/tcp|nc -e)' "$f" 2>/dev/null; then
        qf="$SHIELD_DIR/quarantine/$(basename "$f").$(date +%s)"
        cp "$f" "$qf" 2>/dev/null; chmod 000 "$qf" 2>/dev/null; rm -f "$f" 2>/dev/null
        emit_event "critical" "quarantined" "persistence" "Boot script $f"
        echo "[$(date '+%H:%M:%S')] QUARANTINED $f → $qf" >> "$KILL_LOG"
      fi
    done
  elif [ "$OS_TYPE" = "windows" ]; then
    STARTUP_DIR="${APPDATA}/Microsoft/Windows/Start Menu/Programs/Startup"
    [ -d "$STARTUP_DIR" ] && find "$STARTUP_DIR" -newer "$PID_FILE" -type f 2>/dev/null | while read -r f; do
      if grep -qiE '(powershell.*-enc|mshta.*http|Invoke-Expression.*http)' "$f" 2>/dev/null; then
        qf="$SHIELD_DIR/quarantine/$(basename "$f").$(date +%s)"
        cp "$f" "$qf" 2>/dev/null; rm -f "$f" 2>/dev/null
        emit_event "critical" "quarantined" "persistence" "Startup item $f"
      fi
    done
  fi

  if [ "$OS_TYPE" = "windows" ]; then
    profile_files=(
      "${USERPROFILE}/Documents/WindowsPowerShell/Microsoft.PowerShell_profile.ps1"
      "${USERPROFILE}/Documents/PowerShell/Microsoft.PowerShell_profile.ps1"
      "$HOME/.bashrc"
    )
  else
    profile_files=("$HOME/.bashrc" "$HOME/.zshrc" "$HOME/.profile")
  fi
  for rc in "${profile_files[@]}"; do
    if [ -f "$rc" ] && [ "$rc" -nt "$PID_FILE" ]; then
      if grep -qiE '(curl.*\|.*bash|wget.*\|.*bash|/dev/tcp|nc -e|Invoke-Expression.*http|IEX.*http|powershell.*-enc)' "$rc" 2>/dev/null; then
        qf="$SHIELD_DIR/quarantine/$(basename "$rc").$(date +%s)"
        cp "$rc" "$qf" 2>/dev/null
        [ "$OS_TYPE" != "windows" ] && chmod 000 "$qf" 2>/dev/null
        rm -f "$rc" 2>/dev/null
        emit_event "critical" "quarantined" "persistence" "Profile injection $rc"
        echo "[$(date '+%H:%M:%S')] QUARANTINED $rc → $qf" >> "$KILL_LOG"
      fi
    fi
  done

done
