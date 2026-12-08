# ROCKY SHIELD v4.0 — Metallic Edition

**Bold. Modern. Secure.**

Auto-killing security system for **Linux (Termux & native)** and **Windows (Git Bash)**. Scans, detects, and **destroys** malware, reverse shells, crypto miners, and suspicious activity in real-time.

## 🆕 v4.0 New Features

### Modern Metallic Interface
- **Bold Black/Red/Blue Metallic Theme** - Professional, eye-catching design
- **Animated Metallic Shield Hero** - Pulsing gradient shield graphics
- **Scanlines Overlay** - Retro-futuristic aesthetic
- **Glassmorphism Cards** - Frosted glass effect with backdrop blur

### Interactive Controls
- **System Health Dial** - Visual health score indicator with rotating needle
- **Threat Level Dial** - Real-time threat severity visualization
- **Toggle Switches** - Smooth, animated toggle controls for all settings
- **Auto-Kill Sensitivity Slider** - Adjustable threat response threshold

### Real-Time Monitoring
- **System Metrics Dashboard** - CPU, RAM, Disk, Network usage with progress bars
- **Process Manager** - GUI process list with kill/inspect actions
- **Health Score Calculation** - Algorithmic system health assessment
- **Offline Mode Detection** - Automatic offline status indicator
- **RAM Optimization Toggle** - Memory-efficient operation mode

### Enhanced Navigation
- **Tab-Based Interface** - Dashboard, Processes, Network, Quarantine, Schedule, Rules
- **Quick Actions Grid** - One-click access to common commands
- **Control Panel** - Centralized toggle switches for all major settings
- **Status Badges** - Real-time monitor and auto-kill status indicators

### API Endpoints (v4.0)
- `/api/metrics` - Get system resource metrics (JSON)
- `/api/processes` - Get running process list (JSON)
- `/api/health` - Get system health score (JSON)
- `/api/offline` - Check offline status (JSON)
- `/api/kill_process/<pid>` - Kill a process by PID (POST)

### Technical Improvements
- **psutil Integration** - Real-time system monitoring
- **JSON API** - RESTful endpoints for external integrations
- **Enhanced WebSocket** - Improved real-time command execution
- **Responsive Design** - Mobile-friendly layout
- **Modular CSS** - CSS custom properties for easy theming

---

## Platform Support

| Feature | Termux (Android) | Linux | Windows (Git Bash) |
|---|---|---|---|
| Process audit | ✓ | ✓ | ✓ (tasklist) |
| Network monitor | ✓ (ss) | ✓ (ss/netstat) | ✓ (netstat) |
| Package audit | ✓ (dpkg) | ✓ (dpkg/rpm/pacman) | ✓ (winget/wmic) |
| File integrity | ✓ | ✓ | ✓ (.exe/.dll) |
| Persistence check | ✓ (cron + boot) | ✓ (cron + systemd) | ✓ (Task Scheduler + Registry) |
| Startup protection | ✓ (~/.termux/boot) | ✓ (autostart) | ✓ (Startup folder) |
| Profile protection | ✓ (.bashrc) | ✓ (.bashrc/.zshrc) | ✓ (PS profile + .bashrc) |
| Permissions audit | ✓ | ✓ | ✓ (icacls) |
| Notifications | ✓ (termux-notification) | ✓ (notify-send) | ✓ (PowerShell toast) |
| Auto-kill | ✓ (kill -9) | ✓ (kill -9) | ✓ (taskkill /F) |

## What It Does

### 8-Layer Scanning
1. **Package Audit** — Tracks every installed package, auto-removes dangerous ones
2. **Network Monitor** — Kills external listeners and C2 connections (ports 4444, 1337, 31337, etc.)
3. **Process Audit** — Kills known malicious tools (nmap, hydra, metasploit, john, hashcat, sqlmap, xmrig…)
4. **Persistence Scan** — Quarantines malicious boot scripts, scheduled tasks, registry run keys, shell profile injections
5. **File Integrity** — SHA256 hashing of all binaries, detects tampering
6. **Permission Audit** — Removes world-write permissions from unexpected files
7. **Script Package Audit** — Removes malicious pip/npm packages
8. **Suspicious File Scan** — Detects reverse shells, curl-pipe-bash, base64-encoded payloads, PowerShell downloaders

### Auto-Kill
When enabled (`shield autokill on`), the monitor **immediately kills**:
- Reverse shell processes (`/dev/tcp`, `bash -i`, `nc -e`, PowerShell downloaders)
- Network attack tools (nmap, hydra, metasploit, aircrack)
- Crypto miners (xmrig, minerd, stratum, cpuminer)
- Suspicious outbound connections (known C2 ports)
- External listeners on non-localhost ports
- Modified shell profiles / PowerShell profiles with injected code
- Malicious startup scripts / scheduled tasks

### Quarantine
Suspicious files are moved to `~/.rocky-shield/quarantine/` with permissions locked.

---

## Install

### Windows (Git Bash)

**Requirements:** [Git for Windows](https://git-scm.com/download/win) (provides Git Bash + bash interpreter)

```bash
# Open Git Bash
git clone https://github.com/JonesKapedo/rocky-shield
cd rocky-shield
bash install.sh
```

**Then activate the `shield` command in one of three ways:**

**Option A — Git Bash (easiest):**
```bash
source ~/.bash_profile
shield help
```

**Option B — CMD / PowerShell via shield.bat:**
```cmd
# Add rocky-shield directory to your system PATH, then:
shield help
```

**Option C — PowerShell function:**
```powershell
# Add to your PowerShell profile ($PROFILE):
. "C:\path\to\rocky-shield\shield.ps1"
shield help
```

### Linux / Termux (Android)

```bash
# Termux
pkg install git -y
git clone https://github.com/JonesKapedo/rocky-shield
cd rocky-shield
bash install.sh

# Then activate:
source ~/.bashrc
```

**Termux extras (optional):**
1. Install [Termux:Boot](https://f-droid.org/packages/com.termux.boot/) — open it once to enable auto-start
2. Install [Termux:Widget](https://f-droid.org/packages/com.termux.widget/) — widget shortcut
3. Install [Termux:API](https://f-droid.org/packages/com.termux.api/) — desktop notifications

---

## Commands

| Command | Description |
|---------|-------------|
| `shield` | Full 8-layer scan |
| `shield quick` | Quick scan (processes + network only) |
| `shield proc` | Process audit only |
| `shield net` | Network monitor only |
| `shield files` | Suspicious file scan |
| `shield persist` | Persistence / startup check |
| `shield integrity` | File integrity check |
| `shield perms` | Permission audit |
| `shield scripts` | pip/npm package audit |
| `shield start` | Start real-time monitor daemon |
| `shield stop` | Stop monitor + watchdog |
| `shield status` | Show current status |
| `shield autokill on\|off` | Toggle auto-kill |
| `shield authorize <tool>` | Whitelist a tool (won't be killed) |
| `shield revoke <tool>` | Remove from whitelist |
| `shield logs` | View recent alerts + kills |
| `shield quarantine` | List quarantined files |
| `shield restore <file>` | Restore a quarantined file |

---

## Architecture

```
~/.rocky-shield/
├── rockyshield.sh          # Main scanner (8 layers, cross-platform)
├── monitor.sh              # Real-time daemon (30s loop, cross-platform)
├── autokill.enabled        # Touch this file to enable auto-kill
├── authorized.list         # Whitelisted tools
├── shield.pid / monitor.pid / watchdog.pid
├── baseline/
│   ├── packages.list       # Known-good package state
│   └── hashes.sha256       # File integrity hashes
├── quarantine/             # Quarantined suspicious files
└── logs/
    ├── alerts.log          # All alerts
    ├── kills.log           # All kills/quarantines
    ├── realtime.log        # Monitor daemon log
    ├── boot.log / boot_scan.log
    ├── watchdog.log
    └── scan_*.log          # Individual scan logs

rocky-shield/  (repo root)
├── rockyshield.sh          # Main scanner
├── monitor.sh              # Monitor daemon
├── install.sh              # Cross-platform installer
├── shield.bat              # Windows CMD/PowerShell launcher
├── shield.ps1              # PowerShell function wrapper
├── boot/
│   └── rockyshield-boot    # Auto-start boot script (cross-platform)
├── tasker/
│   └── shield-tasker       # Android Tasker bridge (Termux only)
└── widget/
    └── rockyshield-scan    # Termux:Widget shortcut (Termux only)
```

---

## Windows-Specific Notes

- **Requires Git for Windows** (Git Bash) as the bash interpreter
- `shield.bat` lets you run `shield` from any CMD or PowerShell window (add to PATH)
- `shield.ps1` provides a PowerShell `shield` function you can dot-source in your profile
- Package audit uses `winget` (preferred) or `wmic` — winget requires Windows 10 1809+
- Process monitoring uses `tasklist` for Windows-native processes
- File integrity checks `.exe` and `.dll` files in System32/SysWOW64
- Persistence checks: Startup folder + `HKCU/HKLM\...\Run` registry keys
- Notifications use PowerShell balloon-tip toasts (no extra software needed)
- Auto-kill uses `taskkill /PID <pid> /F`

## Safety Notes

- Auto-kill defaults to **OFF**. Enable it after reviewing what gets killed.
- Check `~/.rocky-shield/logs/kills.log` regularly for false positives.
- Restore quarantined files with `shield restore <filename>`
- Baseline is created on first scan. Re-run `shield` after installing legitimate tools.
- Authorize known tools with `shield authorize <toolname>` to prevent false positives.

## License

MIT — Build it, break it, improve it.
