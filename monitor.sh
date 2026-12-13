#!/usr/bin/env bash
# ROCKY SHIELD — Real-Time Monitor Daemon v2.0
# Cross-platform: Linux (Termux & native), Windows (Git Bash)
# Watches for suspicious activity every 30 seconds and AUTO-KILLS threats

# ═══════════════════════════════════════════
# OS DETECTION
# ═══════════════════════════════════════════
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
PID_FILE="$SHIELD_DIR/monitor.pid"
AUTO_KILL_FILE="$SHIELD_DIR/autokill.enabled"
CHECK_INTERVAL=30

mkdir -p "$SHIELD_DIR/logs"

AUTO_KILL=false
[ -f "$AUTO_KILL_FILE" ] && AUTO_KILL=true

echo $$ > "$PID_FILE"

log() { echo "[$(date '+%H:%M:%S')] $1" >> "$LOG_FILE"; }

# ─── Platform-aware process list (outputs "pid name cmdline") ───
list_processes() {
  if [ "$OS_TYPE" = "windows" ]; then
    tasklist /FO CSV /NH 2>/dev/null | \
      awk -F'","' '{gsub(/"/,""); print $2, $1, $1}' 2>/dev/null
  else
    ps -eo pid,comm,args --no-headers 2>/dev/null
  fi
}

# ─── Platform-aware kill ───
do_kill() {
  local pid="$1"
  if [ "$OS_TYPE" = "windows" ]; then
    taskkill /PID "$pid" /F 2>/dev/null
  else
    kill -TERM "$pid" 2>/dev/null
    sleep 1
    kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
  fi
}

# ─── Send notification ───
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

# ─── Kill a suspicious process ───
kill_it() {
  local pid="$1" name="$2" reason="$3"
  [ -z "$pid" ] && return
  [ "$pid" = "$$" ] && return
  [ "$pid" = "1" ] && return
  [ "$pid" = "$(cat "$PID_FILE" 2>/dev/null)" ] && return

  if [ "$AUTO_KILL" = true ]; then
    do_kill "$pid"
    log "KILLED $pid ($name) — $reason"
    echo "[$(date '+%H:%M:%S')] KILLED $pid ($name) — $reason" >> "$KILL_LOG"
    send_notification "🛡️ Shield Killed" "$name (PID $pid)"
  else
    log "WOULD KILL $pid ($name) — $reason (auto-kill off)"
  fi
}

# ─── Package listing ───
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

# ─── Network listeners ───
# Returns non-loopback listening addresses (0.0.0.0 = all-interfaces = external)
list_listener_ports() {
  if [ "$OS_TYPE" = "windows" ]; then
    # Only skip true loopback: 127.x.x.x and [::1]
    # 0.0.0.0 and [::] are all-interfaces (externally reachable)
    netstat -ano 2>/dev/null | awk '/LISTENING/ {
      if ($2 !~ /^127\./ && $2 !~ /^\[::1\]/) print $2
    }' | sort
  elif command -v ss &>/dev/null; then
    ss -tlnp 2>/dev/null | awk '{print $4}' | sort
  else
    netstat -tlnp 2>/dev/null | awk '{print $4}' | sort
  fi
}

# ─── PID for a given listening address ───
pid_for_listener() {
  local addr="$1"
  if [ "$OS_TYPE" = "windows" ]; then
    netstat -ano 2>/dev/null | awk -v a="$addr" '/LISTENING/ && $2==a {print $NF}' | head -1
  elif command -v ss &>/dev/null; then
    ss -tlnp 2>/dev/null | grep "$addr" | grep -oP 'pid=\K[0-9]+' | head -1
  fi
}

# ─── Initial snapshots ───
list_packages_names > /tmp/shield_rt_pkgs 2>/dev/null || touch /tmp/shield_rt_pkgs
list_processes > /tmp/shield_rt_procs 2>/dev/null || touch /tmp/shield_rt_procs
list_listener_ports > /tmp/shield_rt_listen 2>/dev/null || touch /tmp/shield_rt_listen

SUSPICIOUS='nc\.exe$|ncat\.exe$|netcat$|nmap\.exe$|hydra$|aircrack|ettercap$|john\.exe$|hashcat\.exe$|sqlmap$|msfconsole$|msfvenom$|xmrig|minerd$|stratum$|slowloris$|hping3$|arpspoof$|dsniff$|reaver$|wifite$'

log "Monitor started (PID: $$, OS: $OS_TYPE, interval: ${CHECK_INTERVAL}s, auto-kill: $AUTO_KILL)"

while true; do
  sleep "$CHECK_INTERVAL"

  # Reload auto-kill setting
  AUTO_KILL=false
  [ -f "$AUTO_KILL_FILE" ] && AUTO_KILL=true

  # ── 1. New packages ──
  list_packages_names > /tmp/shield_new_pkgs 2>/dev/null || touch /tmp/shield_new_pkgs
  new_pkgs=$(comm -23 /tmp/shield_new_pkgs /tmp/shield_rt_pkgs 2>/dev/null)
  if [ -n "$new_pkgs" ]; then
    echo "$new_pkgs" | while read -r p; do
      log "NEW PACKAGE: $p"
      if echo "$p" | grep -qiE '(hack|exploit|crack|keylogger|backdoor|rootkit|trojan|reverse|payload)'; then
        log "DANGEROUS PACKAGE: $p"
        if [ "$AUTO_KILL" = true ]; then
          if $IS_TERMUX; then
            dpkg --purge "$p" 2>/dev/null && log "REMOVED: $p"
          elif [ "$OS_TYPE" = "windows" ]; then
            winget uninstall --name "$p" --silent 2>/dev/null && log "REMOVED: $p"
          fi
        fi
        send_notification "🛡️ Dangerous Package!" "Detected: $p"
      fi
    done
  fi
  mv /tmp/shield_new_pkgs /tmp/shield_rt_pkgs 2>/dev/null

  # ── 2. Suspicious processes ──
  list_processes | grep -iE "$SUSPICIOUS" | while read -r pid comm args; do
    kill_it "$pid" "$comm" "Malicious tool"
  done

  # Reverse shells (Linux/Termux specific patterns)
  if ! [ "$OS_TYPE" = "windows" ]; then
    list_processes | \
      grep -iE '(/dev/tcp|/dev/udp|bash -i|sh -i|python.*-c.*socket.*subprocess|perl.*-c.*socket|nc -e|ncat -e)' | \
      while read -r pid comm args; do
        kill_it "$pid" "$comm" "Reverse shell"
      done
  fi

  # Crypto miners (cross-platform)
  list_processes | \
    grep -iE '(xmrig|minerd|stratum|cpuminer|ccminer|ethminer|nicehash)' | \
    while read -r pid comm args; do
      kill_it "$pid" "$comm" "Crypto miner"
    done

  # ── 3. New listeners ──
  # list_listener_ports() already filters out true loopback (127.x, [::1]).
  # Only skip true loopback here as a safety net for any platform path that
  # may return raw ss/netstat output — 0.0.0.0 and [::] are external.
  list_listener_ports > /tmp/shield_new_listen 2>/dev/null || touch /tmp/shield_new_listen
  comm -23 /tmp/shield_new_listen /tmp/shield_rt_listen 2>/dev/null | while read -r port; do
    [ -z "$port" ] && continue
    if echo "$port" | grep -qvE '^127\.|^\[::1\]'; then
      log "NEW EXTERNAL LISTENER: $port"
      pid=$(pid_for_listener "$port")
      [ -n "$pid" ] && kill_it "$pid" "listener-$port" "New external listener on $port"
    fi
  done
  mv /tmp/shield_new_listen /tmp/shield_rt_listen 2>/dev/null

  # ── 4. Suspicious outbound (C2 ports) ──
  if [ "$OS_TYPE" = "windows" ]; then
    # netstat -ano format: Proto LocalAddr ForeignAddr State PID
    # Extract port from ForeignAddr (field $3) after the last colon
    netstat -ano 2>/dev/null | awk '/ESTABLISHED/ {
      n = split($3, parts, ":")
      remote_port = parts[n] + 0
      if (remote_port == 4444 || remote_port == 5555 || remote_port == 6666 ||
          remote_port == 7777 || remote_port == 8888 || remote_port == 9999 ||
          remote_port == 1337 || remote_port == 31337 ||
          remote_port == 12345 || remote_port == 54321)
        print $NF, $3
    }' | while read -r pid foreign; do
      log "SUSPICIOUS OUTBOUND: $foreign (PID $pid)"
      [ -n "$pid" ] && kill_it "$pid" "c2-connection" "C2 connection $foreign"
    done
  elif command -v ss &>/dev/null; then
    ss -tnp 2>/dev/null | grep ESTAB | \
      grep -E ':(4444|5555|6666|7777|8888|9999|1337|31337|12345|54321) ' | while read -r line; do
      log "SUSPICIOUS OUTBOUND: $line"
      pid=$(echo "$line" | grep -oP 'pid=\K[0-9]+' | head -1)
      [ -n "$pid" ] && kill_it "$pid" "c2-connection" "C2 port connection"
    done
  fi

  # ── 5. Boot script / startup tampering (platform-specific) ──
  if $IS_TERMUX; then
    BOOT_DIR="$HOME/.termux/boot"
    [ -d "$BOOT_DIR" ] && find "$BOOT_DIR" -newer "$PID_FILE" -type f 2>/dev/null | while read -r f; do
      log "BOOT SCRIPT MODIFIED: $f"
      if grep -qiE '(curl.*\|.*bash|wget.*\|.*bash|/dev/tcp|nc -e)' "$f" 2>/dev/null; then
        log "MALICIOUS BOOT SCRIPT: $f"
        qf="$SHIELD_DIR/quarantine/$(basename "$f").$(date +%s)"
        cp "$f" "$qf" 2>/dev/null; chmod 000 "$qf" 2>/dev/null; rm -f "$f" 2>/dev/null
        log "QUARANTINED: $f → $qf"
      fi
    done
  elif [ "$OS_TYPE" = "windows" ]; then
    STARTUP_DIR="${APPDATA}/Microsoft/Windows/Start Menu/Programs/Startup"
    [ -d "$STARTUP_DIR" ] && find "$STARTUP_DIR" -newer "$PID_FILE" -type f 2>/dev/null | while read -r f; do
      log "STARTUP MODIFIED: $f"
      if grep -qiE '(powershell.*-enc|mshta.*http|regsvr32.*\/s.*http|Invoke-Expression.*http)' "$f" 2>/dev/null; then
        log "MALICIOUS STARTUP: $f"
        qf="$SHIELD_DIR/quarantine/$(basename "$f").$(date +%s)"
        cp "$f" "$qf" 2>/dev/null
        icacls "$qf" /deny Everyone:"(F)" 2>/dev/null
        rm -f "$f" 2>/dev/null
        log "QUARANTINED: $f → $qf"
      fi
    done
  fi

  # ── 6. Shell / PowerShell profile tampering ──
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
      log "PROFILE MODIFIED: $rc"
      if grep -qiE '(curl.*\|.*bash|wget.*\|.*bash|/dev/tcp|nc -e|reverse|Invoke-Expression.*http|IEX.*http|powershell.*-enc)' "$rc" 2>/dev/null; then
        log "MALICIOUS PROFILE: $rc"
        qf="$SHIELD_DIR/quarantine/$(basename "$rc").$(date +%s)"
        cp "$rc" "$qf" 2>/dev/null
        if [ "$OS_TYPE" = "windows" ]; then
          icacls "$qf" /deny Everyone:"(F)" 2>/dev/null
        else
          chmod 000 "$qf" 2>/dev/null
        fi
        rm -f "$rc" 2>/dev/null
        log "QUARANTINED: $rc → $qf"
      fi
    fi
  done

done
