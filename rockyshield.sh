#!/usr/bin/env bash
# ROCKY SHIELD v3.0 — Cross-Platform Security Monitor
# Supports: Linux (Termux & native), Windows (Git Bash)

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

# ═══════════════════════════════════════════
# PATHS
# ═══════════════════════════════════════════
SHIELD_DIR="${SHIELD_DIR:-$HOME/.rocky-shield}"
LOG_DIR="$SHIELD_DIR/logs"
BASELINE_DIR="$SHIELD_DIR/baseline"
QUARANTINE_DIR="$SHIELD_DIR/quarantine"
ALERT_LOG="$LOG_DIR/alerts.log"
KILL_LOG="$LOG_DIR/kills.log"
SCAN_LOG="$LOG_DIR/scan_$(date +%Y%m%d_%H%M%S).log"
PID_FILE="$SHIELD_DIR/shield.pid"
MON_PID_FILE="$SHIELD_DIR/monitor.pid"
WATCHDOG_PID_FILE="$SHIELD_DIR/watchdog.pid"
AUTO_KILL_FILE="$SHIELD_DIR/autokill.enabled"
AUTH_FILE="$SHIELD_DIR/authorized.list"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

mkdir -p "$LOG_DIR" "$BASELINE_DIR" "$QUARANTINE_DIR"
touch "$ALERT_LOG" "$KILL_LOG" "$AUTH_FILE"

AUTO_KILL=false
[ -f "$AUTO_KILL_FILE" ] && AUTO_KILL=true

log()   { echo -e "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$SCAN_LOG"; }
alert() { echo -e "${RED}[ALERT]${NC} $1" | tee -a "$SCAN_LOG" "$ALERT_LOG"; echo; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $1"  | tee -a "$SCAN_LOG"; }
ok()    { echo -e "${GREEN}[OK]${NC} $1"     | tee -a "$SCAN_LOG"; }
info()  { echo -e "${CYAN}[INFO]${NC} $1"    | tee -a "$SCAN_LOG"; }
header(){ echo -e "\n${BOLD}══════════════════════════════════════\n $1\n══════════════════════════════════════${NC}" | tee -a "$SCAN_LOG"; }

# ═══════════════════════════════════════════
# PLATFORM HELPERS
# ═══════════════════════════════════════════

# Directories to watch for binary/executable tampering
get_bin_dirs() {
  if $IS_TERMUX; then
    echo "/data/data/com.termux/files/usr/bin"
    echo "/data/data/com.termux/files/usr/lib"
  elif [ "$OS_TYPE" = "windows" ]; then
    echo "C:/Windows/System32"
    echo "C:/Windows/SysWOW64"
  else
    echo "/usr/bin"
    echo "/usr/local/bin"
    echo "/bin"
    echo "/sbin"
  fi
}

# Startup/boot persistence directories
get_boot_dirs() {
  if $IS_TERMUX; then
    echo "$HOME/.termux/boot"
  elif [ "$OS_TYPE" = "windows" ]; then
    # Git Bash translates %APPDATA% as $APPDATA
    echo "${APPDATA}/Microsoft/Windows/Start Menu/Programs/Startup"
    echo "${USERPROFILE}/AppData/Roaming/Microsoft/Windows/Start Menu/Programs/Startup"
  else
    echo "/etc/init.d"
    echo "/etc/rc.local"
    echo "${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
  fi
}

# Shell profile files to watch for injection
get_shell_profiles() {
  if [ "$OS_TYPE" = "windows" ]; then
    echo "${USERPROFILE}/Documents/WindowsPowerShell/Microsoft.PowerShell_profile.ps1"
    echo "${USERPROFILE}/Documents/PowerShell/Microsoft.PowerShell_profile.ps1"
    echo "$HOME/.bashrc"
    echo "$HOME/.bash_profile"
  else
    echo "$HOME/.bashrc"
    echo "$HOME/.zshrc"
    echo "$HOME/.profile"
    echo "$HOME/.bash_profile"
  fi
}

# List installed packages — outputs "name version" per line
list_packages() {
  if $IS_TERMUX; then
    dpkg -l 2>/dev/null | grep '^ii' | awk '{print $2, $3}' | sort
  elif [ "$OS_TYPE" = "windows" ]; then
    # Try winget first, fall back to wmic
    if command -v winget &>/dev/null; then
      winget list --accept-source-agreements 2>/dev/null | \
        tail -n +4 | awk 'NF>=2 {print $1, $NF}' | sort
    else
      wmic product get Name,Version /FORMAT:CSV 2>/dev/null | \
        tail -n +2 | awk -F',' 'NF>=3 {gsub(/\r/,""); print $2, $3}' | sort
    fi
  else
    # Native Linux — try dpkg, rpm, pacman in order
    if command -v dpkg &>/dev/null; then
      dpkg -l 2>/dev/null | grep '^ii' | awk '{print $2, $3}' | sort
    elif command -v rpm &>/dev/null; then
      rpm -qa --queryformat '%{NAME} %{VERSION}\n' 2>/dev/null | sort
    elif command -v pacman &>/dev/null; then
      pacman -Q 2>/dev/null | sort
    fi
  fi
}

# Remove a dangerous package
remove_package() {
  local pkg="$1"
  if $IS_TERMUX; then
    dpkg --purge "$pkg" 2>/dev/null
  elif [ "$OS_TYPE" = "windows" ]; then
    winget uninstall --name "$pkg" --silent 2>/dev/null || \
    wmic product where "Name='$pkg'" call uninstall /nointeractive 2>/dev/null
  else
    command -v apt-get &>/dev/null && apt-get -y remove "$pkg" 2>/dev/null && return
    command -v dnf     &>/dev/null && dnf -y remove "$pkg"     2>/dev/null && return
    command -v pacman  &>/dev/null && pacman -R --noconfirm "$pkg" 2>/dev/null
  fi
}

# List running processes — outputs "pid name cmdline" per line
list_processes() {
  if [ "$OS_TYPE" = "windows" ]; then
    # Use PowerShell to get full process list including command lines
    powershell.exe -NoProfile -Command \
      "Get-Process | ForEach-Object { \$id=\$_.Id; \$name=\$_.ProcessName; try { \$cmd=(Get-WmiObject Win32_Process -Filter \"ProcessId=\$id\" -ErrorAction Stop).CommandLine } catch { \$cmd=\$name }; Write-Output \"\$id \$name \$cmd\" }" \
      2>/dev/null | grep -v '^$' || \
    tasklist /FO CSV /NH 2>/dev/null | \
      awk -F'","' '{gsub(/"/,""); print $2, $1, $1}'
  else
    ps -eo pid,comm,args --no-headers 2>/dev/null
  fi
}

# Kill a process by PID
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

# List TCP listening sockets — outputs address:port per line
list_listeners() {
  if [ "$OS_TYPE" = "windows" ]; then
    netstat -ano 2>/dev/null | grep " LISTENING" | awk '{print $2, $5}'
  elif command -v ss &>/dev/null; then
    ss -tlnp 2>/dev/null
  else
    netstat -tlnp 2>/dev/null
  fi
}

# List established TCP connections
list_established() {
  if [ "$OS_TYPE" = "windows" ]; then
    netstat -ano 2>/dev/null | grep " ESTABLISHED"
  elif command -v ss &>/dev/null; then
    ss -tnp 2>/dev/null | grep ESTAB
  else
    netstat -tnp 2>/dev/null | grep ESTABLISHED
  fi
}

# Extract PID from a listener/connection line (POSIX-friendly)
extract_pid_from_listener() {
  local line="$1"
  if [ "$OS_TYPE" = "windows" ]; then
    echo "$line" | awk '{print $NF}'
  else
    echo "$line" | sed -n 's/.*pid=\([0-9][0-9]*\).*/\1/p' | head -1
  fi
}

# Compute SHA256 of a file
sha256_file() {
  local f="$1"
  if [ "$OS_TYPE" = "windows" ]; then
    # certutil is available on all Windows versions
    certutil -hashfile "$f" SHA256 2>/dev/null | grep -v ":" | tr -d ' \r'
    echo "  $f"
  else
    sha256sum "$f" 2>/dev/null
  fi
}

# Send a desktop/system notification
send_notification() {
  local title="$1" content="$2"
  if [ "$OS_TYPE" = "windows" ]; then
    # PowerShell balloon-tip toast (works without admin rights)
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
    notify-send "$title" "$content" 2>/dev/null
  fi
}

# ─── Check if package/tool is authorized ───
is_authorized() {
  grep -qi "^$1$" "$AUTH_FILE" 2>/dev/null
}

# ─── KILL FUNCTION ───
kill_suspicious() {
  local pid="$1" name="$2" reason="$3"
  [ -z "$pid" ] && return
  [ "$pid" = "$$" ] && return
  [ "$pid" = "1" ] && return
  [ "$pid" = "$(cat "$MON_PID_FILE" 2>/dev/null)" ] && return
  [ "$pid" = "$(cat "$WATCHDOG_PID_FILE" 2>/dev/null)" ] && return

  if is_authorized "$name"; then
    warn "SKIPPED authorized tool: $name (PID $pid)"
    return
  fi

  if [ "$AUTO_KILL" = true ]; then
    do_kill "$pid"
    log "KILLED PID $pid ($name) — $reason"
    echo "[$(date '+%H:%M:%S')] KILLED PID $pid ($name) — $reason" >> "$KILL_LOG"
    send_notification "🛡️ Shield Killed" "Killed: $name (PID $pid)"
  else
    warn "Would kill PID $pid ($name) — $reason (auto-kill off)"
  fi
}

# ─── QUARANTINE FUNCTION ───
quarantine_file() {
  local filepath="$1" reason="$2"
  [ ! -f "$filepath" ] && return
  local qf="$QUARANTINE_DIR/$(basename "$filepath").$(date +%s)"
  cp "$filepath" "$qf" 2>/dev/null
  if [ "$OS_TYPE" = "windows" ]; then
    icacls "$qf" /deny Everyone:"(F)" 2>/dev/null
  else
    chmod 000 "$qf" 2>/dev/null
  fi
  rm -f "$filepath" 2>/dev/null
  log "QUARANTINED: $filepath → $qf — $reason"
  echo "[$(date '+%H:%M:%S')] QUARANTINED: $filepath — $reason" >> "$KILL_LOG"
  send_notification "🛡️ Quarantined" "$(basename "$filepath") — $reason"
}

# ═══════════════════════════════════════════
# SCAN FUNCTIONS
# ═══════════════════════════════════════════

scan_packages() {
  header "PACKAGE AUDIT"
  local pkg_list="$BASELINE_DIR/packages.list"

  if [ "$OS_TYPE" = "windows" ] && ! command -v winget &>/dev/null && ! command -v wmic &>/dev/null; then
    warn "No supported package manager found on Windows (winget/wmic). Skipping package audit."
    return
  fi

  list_packages > /tmp/shield_cur_pkgs

  if [ -f "$pkg_list" ]; then
    comm -23 "$pkg_list" /tmp/shield_cur_pkgs | while read -r line; do
      local pkgname
      pkgname=$(echo "$line" | awk '{print $1}')
      if is_authorized "$pkgname"; then
        info "Authorized package installed: $pkgname"
      else
        alert "NEW package: $line"
        if echo "$pkgname" | grep -qiE '(hack|exploit|crack|keylogger|sniff|spoof|backdoor|rootkit|trojan|reverse|payload)'; then
          alert "DANGEROUS: $pkgname"
          [ "$AUTO_KILL" = true ] && remove_package "$pkgname" && ok "Removed: $pkgname"
        fi
      fi
    done
    comm -13 "$pkg_list" /tmp/shield_cur_pkgs | while read -r line; do warn "Removed: $line"; done
    cp /tmp/shield_cur_pkgs "$pkg_list"
  else
    info "Creating package baseline ($(wc -l < /tmp/shield_cur_pkgs) packages)"
    cp /tmp/shield_cur_pkgs "$pkg_list"
  fi
  grep -iE '(hack|exploit|crack|keylogger|sniff|spoof|backdoor|rootkit|trojan)' /tmp/shield_cur_pkgs | while read -r line; do
    local pn
    pn=$(echo "$line" | awk '{print $1}')
    is_authorized "$pn" || alert "Suspicious package: $line"
  done
}

scan_network() {
  header "NETWORK MONITOR"
  if [ "$OS_TYPE" = "windows" ]; then
    # netstat -ano format: "Proto  Local          Foreign        State        PID"
    # External listeners: skip ONLY true loopback (127.x.x.x and [::1])
    # 0.0.0.0 and [::] bind to ALL interfaces and are externally reachable
    netstat -ano 2>/dev/null | awk '/LISTENING/ {
      local_addr = $2
      pid = $NF
      if (local_addr !~ /^127\./ && local_addr !~ /^\[::1\]/)
        print pid, local_addr
    }' | while read -r pid local_addr; do
      alert "External listener: $local_addr (PID $pid)"
      [ -n "$pid" ] && kill_suspicious "$pid" "port-$local_addr" "External listener $local_addr"
    done
    # C2 connections: check the Foreign Address field (field 3), not end-of-line
    # Format: Proto  LocalAddr  ForeignAddr  State  PID
    # ForeignAddr is "ip:port" — extract the port after the last colon
    netstat -ano 2>/dev/null | awk '/ESTABLISHED/ {
      n = split($3, parts, ":")
      remote_port = parts[n] + 0
      if (remote_port == 4444 || remote_port == 5555 || remote_port == 6666 ||
          remote_port == 7777 || remote_port == 8888 || remote_port == 9999 ||
          remote_port == 1337 || remote_port == 31337 ||
          remote_port == 12345 || remote_port == 54321)
        print $NF, $3
    }' | while read -r pid foreign; do
      alert "Suspicious outbound (C2 port): $foreign (PID $pid)"
      [ -n "$pid" ] && kill_suspicious "$pid" "c2-conn" "C2 connection $foreign"
    done
  else
    if command -v ss &>/dev/null; then
      ss -tlnp 2>/dev/null | grep -v "127\.0\.0\.1\|::1" | while read -r line; do
        port=$(echo "$line" | sed -n 's/.*:\([0-9][0-9]*\)[[:space:]].*/\1/p' | tail -1)
        [ -z "$port" ] && continue
        pid=$(echo "$line" | sed -n 's/.*pid=\([0-9][0-9]*\).*/\1/p' | head -1)
        [ -n "$pid" ] && kill_suspicious "$pid" "port-$port" "External listener port $port"
        alert "External listener port $port"
      done
      ss -tnp 2>/dev/null | grep ESTAB | \
        grep -E ':(4444|5555|6666|7777|8888|9999|1337|31337|12345|54321) ' | while read -r line; do
        alert "Suspicious outbound (C2 port): $line"
        pid=$(echo "$line" | sed -n 's/.*pid=\([0-9][0-9]*\).*/\1/p' | head -1)
        [ -n "$pid" ] && kill_suspicious "$pid" "c2-conn" "C2 connection"
      done
    fi
  fi
  ok "Network scan done"
}

scan_processes() {
  header "PROCESS AUDIT"
  local SUSPICIOUS='nc\.exe$|ncat\.exe$|netcat$|nmap\.exe$|hydra$|aircrack|ettercap$|john\.exe$|hashcat\.exe$|sqlmap$|msfconsole$|msfvenom$|xmrig|minerd$|stratum$|slowloris$|hping3$|arpspoof$|dsniff$|reaver$|wifite$'

  list_processes > /tmp/shield_cur_procs

  # Malicious tools
  grep -iE "$SUSPICIOUS" /tmp/shield_cur_procs | while read -r pid comm args; do
    kill_suspicious "$pid" "$comm" "Malicious tool: $comm"
  done

  # Reverse shells
  grep -iE '(/dev/tcp|/dev/udp|bash -i|sh -i|python.*-c.*socket.*subprocess|perl.*-c.*socket|nc -e|ncat -e)' \
    /tmp/shield_cur_procs | while read -r pid comm args; do
    kill_suspicious "$pid" "$comm" "Reverse shell: $args"
  done

  # Crypto miners
  grep -iE '(xmrig|minerd|stratum|cpuminer|ccminer|ethminer|nicehash)' \
    /tmp/shield_cur_procs | while read -r pid comm args; do
    kill_suspicious "$pid" "$comm" "Crypto miner: $comm"
  done

  if [ "$OS_TYPE" != "windows" ]; then
    local zc
    zc=$(ps aux 2>/dev/null | awk '$8 ~ /Z/' | wc -l)
    [ "$zc" -gt 0 ] && warn "$zc zombie process(es)" || ok "No zombies"
  fi
}

scan_persistence() {
  header "PERSISTENCE CHECK"

  # ── Cron / Task Scheduler ──
  if [ "$OS_TYPE" = "windows" ]; then
    info "Checking Windows Task Scheduler..."
    schtasks /Query /FO CSV /NH 2>/dev/null | while IFS=',' read -r name next_run status; do
      name=$(echo "$name" | tr -d '"')
      if echo "$name" | grep -qiE '(hack|exploit|crack|keylogger|miner|backdoor|trojan|payload|rat )'; then
        alert "Suspicious scheduled task: $name"
        [ "$AUTO_KILL" = true ] && schtasks /Delete /TN "$name" /F 2>/dev/null && ok "Deleted task: $name"
      fi
    done
  elif command -v crontab &>/dev/null; then
    local ce
    ce=$(crontab -l 2>/dev/null)
    if [ -n "$ce" ] && ! echo "$ce" | grep -q "^no crontab"; then
      echo "$ce" | while read -r line; do
        echo "  ⏰ $line" | tee -a "$SCAN_LOG"
        if echo "$line" | grep -qiE '(curl.*\|.*bash|wget.*\|.*bash|/dev/tcp|nc |ncat )'; then
          alert "DANGEROUS cron: $line"
          [ "$AUTO_KILL" = true ] && crontab -r 2>/dev/null && ok "Crontab cleared"
        fi
      done
    else
      ok "No crontab entries"
    fi
  fi

  # ── Boot scripts / Startup folder ──
  while IFS= read -r bd; do
    [ -d "$bd" ] || continue
    find "$bd" -type f 2>/dev/null | while read -r f; do
      if grep -qiE '(curl.*\|.*bash|wget.*\|.*bash|/dev/tcp|rm -rf /|powershell.*-enc|mshta|regsvr32|rundll32.*http)' "$f" 2>/dev/null; then
        alert "Malicious startup script: $f"
        quarantine_file "$f" "Malicious startup script"
      fi
    done
  done < <(get_boot_dirs)

  # ── Shell / PowerShell profiles ──
  while IFS= read -r rc; do
    [ -f "$rc" ] || continue
    if grep -qiE '(curl.*\|.*bash|wget.*\|.*bash|/dev/tcp|nc -e|base64.*decode.*bash|eval.*base64|Invoke-Expression|IEX.*http|powershell.*-enc)' "$rc" 2>/dev/null; then
      alert "Injected shell profile: $rc"
      quarantine_file "$rc" "Profile injection"
    fi
  done < <(get_shell_profiles)

  # ── Windows Registry run keys (Windows only) ──
  if [ "$OS_TYPE" = "windows" ]; then
    info "Checking Registry run keys..."
    local reg_keys=(
      "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run"
      "HKLM\\Software\\Microsoft\\Windows\\CurrentVersion\\Run"
    )
    for key in "${reg_keys[@]}"; do
      reg query "$key" 2>/dev/null | grep -v "^$\|^HKEY" | while read -r line; do
        if echo "$line" | grep -qiE '(powershell.*-enc|mshta|wscript|cscript|regsvr32.*http|rundll32.*http|cmd.*\/c.*http)'; then
          alert "Suspicious registry run entry: $line"
        fi
      done
    done
  fi

  ok "Persistence scan done"
}

scan_integrity() {
  header "FILE INTEGRITY"
  local hf="$BASELINE_DIR/hashes.sha256"
  local ch="/tmp/shield_cur_hash"
  > "$ch"

  while IFS= read -r p; do
    [ -d "$p" ] || continue
    if [ "$OS_TYPE" = "windows" ]; then
      find "$p" -type f -name "*.exe" -o -name "*.dll" 2>/dev/null | head -200 | while read -r f; do
        sha256_file "$f" 2>/dev/null
      done
    else
      find "$p" -type f -executable 2>/dev/null | head -500 | while read -r f; do
        sha256sum "$f" 2>/dev/null
      done
    fi
  done < <(get_bin_dirs) | sort > "$ch"

  if [ -f "$hf" ]; then
    local changed
    changed=$(comm -23 <(sort "$hf") <(sort "$ch"))
    [ -n "$changed" ] && {
      alert "MODIFIED files:"
      echo "$changed" | while read -r l; do echo "  ✏️  $l"; done
    } || ok "No file tampering"
    cp "$ch" "$hf"
  else
    info "Creating integrity baseline ($(wc -l < "$ch") files)"
    cp "$ch" "$hf"
  fi

  # Check for hidden executables (Linux/Termux)
  if ! [ "$OS_TYPE" = "windows" ]; then
    while IFS= read -r p; do
      [ -d "$p" ] || continue
      find "$p" -name ".*" -type f -executable 2>/dev/null | while read -r f; do
        alert "Hidden executable: $f"
        quarantine_file "$f" "Hidden executable"
      done
    done < <(get_bin_dirs)
  fi
}

scan_permissions() {
  header "PERMISSION AUDIT"
  if [ "$OS_TYPE" = "windows" ]; then
    info "Checking for world-writable executables in System32..."
    # Check for executables writable by non-admin users (Everyone group)
    icacls "C:/Windows/System32" 2>/dev/null | grep -iE "Everyone.*\(F\)|Everyone.*\(W\)|Everyone.*\(M\)" | head -20 | while read -r line; do
      warn "World-writable system file: $line"
    done
    ok "Permission audit done (Windows)"
  else
    while IFS= read -r p; do
      [ -d "$p" ] || continue
      local ww
      ww=$(find "$p" -type f -perm -002 2>/dev/null | head -20)
      if [ -n "$ww" ]; then
        echo "$ww" | while read -r f; do chmod o-w "$f" 2>/dev/null && ok "Fixed world-writable: $f"; done
      else
        ok "No world-writable executables in $p"
      fi
      local suid
      suid=$(find "$p" -type f \( -perm -4000 -o -perm -2000 \) 2>/dev/null | head -20)
      if [ -n "$suid" ]; then
        echo "$suid" | while read -r f; do chmod u-s,g-s "$f" 2>/dev/null && ok "Removed SUID: $f"; done
      fi
    done < <(get_bin_dirs)
  fi
}

scan_scripts() {
  header "SCRIPT PACKAGE AUDIT"
  if command -v pip &>/dev/null; then
    pip list --format=freeze 2>/dev/null | \
      grep -iE '(backdoor|exploit|hack|keylogger|steal|trojan|evil|malicious)' | while read -r line; do
      alert "Suspicious pip package: $line"
      local pn
      pn=$(echo "$line" | cut -d= -f1)
      [ "$AUTO_KILL" = true ] && pip uninstall -y "$pn" 2>/dev/null && ok "Removed pip: $pn"
    done
    info "pip packages: $(pip list 2>/dev/null | tail -n +3 | wc -l)"
  fi
  if command -v npm &>/dev/null; then
    npm list -g --depth=0 2>/dev/null | \
      grep -iE '(backdoor|exploit|hack|keylogger|trojan|malicious)' | while read -r line; do
      alert "Suspicious npm package: $line"
    done
  fi
}

scan_files() {
  header "SUSPICIOUS FILE SCAN"
  local scan_dirs=()

  if $IS_TERMUX; then
    scan_dirs=("$HOME" "/data/data/com.termux/files/usr/bin" "/data/data/com.termux/files/usr/etc")
  elif [ "$OS_TYPE" = "windows" ]; then
    scan_dirs=("$HOME" "${APPDATA}" "${TEMP:-/tmp}" "${USERPROFILE}/Downloads")
  else
    scan_dirs=("$HOME" "/tmp" "/var/tmp")
  fi

  for sd in "${scan_dirs[@]}"; do
    [ -d "$sd" ] || continue
    find "$sd" \( -name "*.sh" -o -name "*.py" -o -name "*.js" -o -name "*.pl" \
                 -o -name "*.ps1" -o -name "*.bat" -o -name "*.vbs" \) \
      2>/dev/null | head -100 | while read -r f; do
      if grep -qiE \
        '(curl.*\|.*bash|wget.*\|.*bash|/dev/tcp|nc -e|ncat -e|reverse.shell|python.*-c.*import.*socket.*subprocess|base64.*decode.*bash|eval.*base64|Invoke-Expression.*http|IEX.*\(New-Object|mshta.*http|regsvr32.*\/s.*http)' \
        "$f" 2>/dev/null; then
        alert "Malicious pattern in: $f"
        quarantine_file "$f" "Malicious code pattern"
      fi
    done
  done
  ok "File scan done"
}

generate_report() {
  header "SCAN SUMMARY"
  local ac wc_ oc kc
  # grep -c already outputs "0" when no match (exit 1); avoid "|| echo 0" which
  # would double-print, producing "0\n0" and breaking integer comparisons.
  ac=$(grep -c '\[ALERT\]'           "$SCAN_LOG" 2>/dev/null) || ac=0
  wc_=$(grep -c '\[WARN\]'           "$SCAN_LOG" 2>/dev/null) || wc_=0
  oc=$(grep -c '\[OK\]'              "$SCAN_LOG" 2>/dev/null) || oc=0
  kc=$(grep -c 'KILLED\|QUARANTINED' "$KILL_LOG" 2>/dev/null) || kc=0
  echo -e "${BOLD}Results:${NC}"
  echo -e "  ${RED}Alerts:   $ac${NC}"
  echo -e "  ${YELLOW}Warnings: $wc_${NC}"
  echo -e "  ${GREEN}Passed:   $oc${NC}"
  echo -e "  ${RED}Killed:   $kc${NC}"
  echo -e "  Auto-kill: $([ "$AUTO_KILL" = true ] && echo -e "${GREEN}ON${NC}" || echo -e "${YELLOW}OFF${NC}")"
  echo -e "  Platform:  $OS_TYPE$(  $IS_TERMUX && echo ' (Termux)')"
  echo -e "\n  Log: $SCAN_LOG"
  [ "$ac" -gt 0 ] && echo -e "\n${RED}${BOLD}⚠️  ALERTS FOUND — REVIEW LOGS${NC}" || echo -e "\n${GREEN}${BOLD}✓ SYSTEM CLEAN${NC}"
}

# ═══════════════════════════════════════════
# MONITOR (real-time daemon)
# ═══════════════════════════════════════════
start_monitor() {
  local monitor_script
  # Prefer a separate monitor.sh if it exists alongside this script
  monitor_script="$(cd "$(dirname "$0")" && pwd)/monitor.sh"
  if [ ! -f "$monitor_script" ]; then
    monitor_script="$SHIELD_DIR/monitor.sh"
  fi

  if [ -f "$monitor_script" ]; then
    nohup bash "$monitor_script" > /dev/null 2>&1 &
    echo $! > "$MON_PID_FILE"
  else
    # Inline fallback monitor
    nohup bash -c '
      SHIELD_DIR="${SHIELD_DIR:-$HOME/.rocky-shield}"
      LOG="$SHIELD_DIR/logs/realtime.log"
      KILL_LOG="$SHIELD_DIR/logs/kills.log"
      PID_FILE="$SHIELD_DIR/monitor.pid"
      AK_FILE="$SHIELD_DIR/autokill.enabled"
      echo $$ > "$PID_FILE"
      log() { echo "[$(date +%H:%M:%S)] $1" >> "$LOG"; }
      log "Inline monitor started (PID: $$)"
      while true; do
        sleep 30
        AK=false; [ -f "$AK_FILE" ] && AK=true
        SUSP="nc\.exe$|ncat\.exe$|netcat$|nmap$|hydra$|xmrig|minerd$|msfconsole$"
        if command -v tasklist &>/dev/null; then
          tasklist /FO CSV /NH 2>/dev/null | awk -F"," "{gsub(/\"/,\"\"); print \$2, \$1, \$1}" | \
            grep -iE "$SUSP" | while read -r pid comm args; do
            log "SUSPICIOUS: $comm (PID $pid)"
            [ "$AK" = true ] && taskkill /PID "$pid" /F 2>/dev/null && log "KILLED $pid"
          done
        else
          ps -eo pid,comm,args --no-headers 2>/dev/null | grep -iE "$SUSP" | while read -r pid comm args; do
            log "SUSPICIOUS: $comm (PID $pid)"
            [ "$AK" = true ] && kill -9 "$pid" 2>/dev/null && log "KILLED $pid"
          done
        fi
      done
    ' > /dev/null 2>&1 &
    echo $! > "$MON_PID_FILE"
  fi
  echo -e "${GREEN}✓ Monitor started (PID: $(cat "$MON_PID_FILE"))${NC}"
}

stop_monitor() {
  local stopped=""
  if [ -f "$MON_PID_FILE" ]; then
    local mpid
    mpid=$(cat "$MON_PID_FILE")
    if [ "$OS_TYPE" = "windows" ]; then
      taskkill /PID "$mpid" /F 2>/dev/null && stopped="monitor"
    else
      kill "$mpid" 2>/dev/null && stopped="monitor"
    fi
    rm -f "$MON_PID_FILE"
  fi
  if [ -f "$WATCHDOG_PID_FILE" ]; then
    local wpid
    wpid=$(cat "$WATCHDOG_PID_FILE")
    if [ "$OS_TYPE" = "windows" ]; then
      taskkill /PID "$wpid" /F 2>/dev/null && stopped="$stopped watchdog"
    else
      kill "$wpid" 2>/dev/null && stopped="$stopped watchdog"
    fi
    rm -f "$WATCHDOG_PID_FILE"
  fi
  pkill -f "shield.*monitor" 2>/dev/null || true
  [ -n "$stopped" ] && echo -e "${GREEN}✓ Stopped: $stopped${NC}" || echo -e "${YELLOW}No monitor running${NC}"
}

# ═══════════════════════════════════════════
# MAIN COMMAND DISPATCHER
# ═══════════════════════════════════════════

clear 2>/dev/null
echo -e "${BOLD}"
echo "  ██████╗  ██████╗  ██████╗██╗  ██╗██╗   ██╗"
echo "  ██╔══██╗██╔═══██╗██╔════╝██║ ██╔╝╚██╗ ██╔╝"
echo "  ██████╔╝██║   ██║██║     █████╔╝  ╚████╔╝ "
echo "  ██╔══██╗██║   ██║██║     ██╔═██╗   ╚██╔╝  "
echo "  ██║  ██║╚██████╔╝╚██████╗██║  ██╗   ██║   "
echo "  ╚═╝  ╚═╝ ╚═════╝  ╚═════╝╚═╝  ╚═╝   ╚═╝   "
echo -e "  ${CYAN}SHIELD v3.0 — Cross-Platform Security${NC}${NC}"
echo -e "  $(date) | Platform: $OS_TYPE$($IS_TERMUX && echo ' (Termux)') | Auto-kill: $([ "$AUTO_KILL" = true ] && echo ON || echo OFF)${NC}"
echo ""

case "${1:-full}" in
  # ── Full scan ──
  full|scan)
    scan_packages; scan_network; scan_processes; scan_persistence
    scan_integrity; scan_permissions; scan_scripts; scan_files
    generate_report
    ;;

  # ── Quick scan (processes + network only) ──
  quick)
    scan_processes; scan_network
    generate_report
    ;;

  # ── Individual scans ──
  pkg|packages)    scan_packages ;;
  net|network)     scan_network ;;
  proc|processes)  scan_processes ;;
  persist)         scan_persistence ;;
  integrity)       scan_integrity ;;
  perms)           scan_permissions ;;
  scripts)         scan_scripts ;;
  files)           scan_files ;;

  # ── Monitor control ──
  start)
    start_monitor
    ;;
  stop)
    stop_monitor
    ;;
  restart)
    stop_monitor
    sleep 2
    start_monitor
    ;;
  status)
    echo -e "${BOLD}Shield Status:${NC}"
    echo -e "  Platform:  $OS_TYPE$($IS_TERMUX && echo ' (Termux)')"
    if [ -f "$MON_PID_FILE" ] && kill -0 "$(cat "$MON_PID_FILE")" 2>/dev/null; then
      echo -e "  Monitor:  ${GREEN}RUNNING${NC} (PID $(cat "$MON_PID_FILE"))"
    else
      echo -e "  Monitor:  ${RED}STOPPED${NC}"
    fi
    if [ -f "$WATCHDOG_PID_FILE" ] && kill -0 "$(cat "$WATCHDOG_PID_FILE")" 2>/dev/null; then
      echo -e "  Watchdog: ${GREEN}RUNNING${NC} (PID $(cat "$WATCHDOG_PID_FILE"))"
    else
      echo -e "  Watchdog: ${RED}STOPPED${NC}"
    fi
    echo -e "  Auto-kill: $([ "$AUTO_KILL" = true ] && echo -e "${GREEN}ON${NC}" || echo -e "${YELLOW}OFF${NC}")"
    _auth=$(wc -l < "$AUTH_FILE" 2>/dev/null) || _auth=0
    _alerts=$(grep -c '\[ALERT\]' "$ALERT_LOG" 2>/dev/null) || _alerts=0
    _kills=$(grep -c 'KILLED\|QUARANTINED' "$KILL_LOG" 2>/dev/null) || _kills=0
    echo -e "  Authorized: ${_auth} tools"
    echo -e "  Alerts: ${_alerts}"
    echo -e "  Kills:  ${_kills}"
    ;;

  # ── Auto-kill toggle ──
  autokill)
    case "${2:-status}" in
      on)   touch "$AUTO_KILL_FILE"; echo -e "${RED}AUTO-KILL ENABLED${NC}" ;;
      off)  rm -f "$AUTO_KILL_FILE"; echo -e "${YELLOW}AUTO-KILL DISABLED${NC}" ;;
      *)    [ "$AUTO_KILL" = true ] && echo "ON" || echo "OFF" ;;
    esac
    ;;

  # ── Authorize a tool/package (whitelist) ──
  authorize)
    if [ -z "$2" ]; then
      echo -e "${BOLD}Authorized tools:${NC}"
      while read -r t; do echo "  ✓ $t"; done < "$AUTH_FILE"
      echo ""
      echo "Usage: shield authorize <toolname>"
      echo "Example: shield authorize nmap"
    else
      tool=$(echo "$2" | tr '[:upper:]' '[:lower:]')
      if is_authorized "$tool"; then
        echo -e "${YELLOW}$tool is already authorized${NC}"
      else
        echo "$tool" >> "$AUTH_FILE"
        echo -e "${GREEN}✓ Authorized: $tool${NC}"
        echo -e "  Shield will NOT kill or flag this tool."
      fi
    fi
    ;;

  # ── Revoke authorization ──
  revoke)
    if [ -z "$2" ]; then
      echo -e "${BOLD}Authorized tools:${NC}"
      while read -r t; do echo "  ✓ $t"; done < "$AUTH_FILE"
      echo ""
      echo "Usage: shield revoke <toolname>"
    else
      tool=$(echo "$2" | tr '[:upper:]' '[:lower:]')
      if is_authorized "$tool"; then
        sed -i "/^${tool}$/d" "$AUTH_FILE"
        echo -e "${RED}✓ Revoked: $tool${NC}"
        echo -e "  Shield will now monitor this tool."
      else
        echo -e "${YELLOW}$tool is not in the authorized list${NC}"
      fi
    fi
    ;;

  # ── View logs ──
  logs)
    echo -e "${BOLD}── Recent Alerts ──${NC}"
    tail -30 "$ALERT_LOG" 2>/dev/null || echo "No alerts yet"
    echo ""
    echo -e "${BOLD}── Recent Kills/Quarantines ──${NC}"
    tail -20 "$KILL_LOG" 2>/dev/null || echo "No kills yet"
    ;;

  # ── Quarantine management ──
  quarantine)
    echo -e "${BOLD}Quarantined files:${NC}"
    ls -la "$QUARANTINE_DIR" 2>/dev/null || echo "  (empty)"
    echo ""
    echo "Restore: shield restore <filename>"
    ;;
  restore)
    if [ -z "$2" ]; then
      echo "Usage: shield restore <filename>"
      ls "$QUARANTINE_DIR" 2>/dev/null
    else
      qf=$(find "$QUARANTINE_DIR" -name "$2*" -type f 2>/dev/null | head -1)
      if [ -n "$qf" ]; then
        orig="$HOME/$(basename "$2")"
        cp "$qf" "$orig" 2>/dev/null
        if [ "$OS_TYPE" = "windows" ]; then
          icacls "$orig" /reset 2>/dev/null
        else
          chmod 644 "$orig" 2>/dev/null
        fi
        echo -e "${GREEN}✓ Restored: $orig${NC}"
      else
        echo -e "${RED}Not found in quarantine${NC}"
      fi
    fi
    ;;

  # ── Help ──
  help|--help|-h)
    echo -e "${BOLD}SHIELD v3.0 — Commands${NC}"
    echo ""
    echo -e "  ${CYAN}Scans:${NC}"
    echo "    shield              Full 8-layer scan"
    echo "    shield quick        Quick scan (processes + network)"
    echo "    shield pkg          Package audit"
    echo "    shield net          Network monitor"
    echo "    shield proc         Process audit"
    echo "    shield persist      Persistence check"
    echo "    shield integrity    File integrity"
    echo "    shield perms        Permission audit"
    echo "    shield scripts      Python/Node audit"
    echo "    shield files        Suspicious file scan"
    echo ""
    echo -e "  ${CYAN}Monitor:${NC}"
    echo "    shield start        Start real-time monitor"
    echo "    shield stop         Stop monitor + watchdog"
    echo "    shield restart      Restart monitor"
    echo "    shield status       Show status"
    echo ""
    echo -e "  ${CYAN}Authorization:${NC}"
    echo "    shield authorize <tool>   Whitelist a tool (won't be killed)"
    echo "    shield authorize          List authorized tools"
    echo "    shield revoke <tool>      Remove from whitelist"
    echo ""
    echo -e "  ${CYAN}Other:${NC}"
    echo "    shield autokill on|off    Toggle auto-kill"
    echo "    shield logs               View alerts + kills"
    echo "    shield quarantine         List quarantined files"
    echo "    shield restore <file>     Restore quarantined file"
    echo ""
    echo -e "  ${CYAN}Platform: $OS_TYPE$($IS_TERMUX && echo ' (Termux)')${NC}"
    ;;

  *)
    echo "Unknown command: $1"
    echo "Run 'shield help' for commands"
    ;;
esac
