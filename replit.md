# Rocky Shield

Cross-platform security monitor for detecting and killing malware, reverse shells, crypto miners, and suspicious activity.

## Platforms
- **Android/Termux** (original target)
- **Linux** (native)
- **Windows** — via Git Bash (added in this session)

## How to run

### Web Dashboard (GUI)
```bash
cd dashboard && python app.py
# Open http://localhost:5000 in browser
```

**First run:** the app redirects to account setup. Create a username/password — stored locally in `dashboard/shield.db`.

**Pages:**
- `/` → animated splash screen (5s, auto-redirects)
- `/setup` → first-time account creation
- `/login` → operator login
- `/dashboard` → main terminal (shell command box + status sidebar)
- `/usage` → command reference + credits to Turb1n3z

### Command-line only (no GUI)
```bash
bash rockyshield.sh          # full scan
bash rockyshield.sh quick    # quick scan
bash rockyshield.sh help     # all commands
```

### On Windows (Git Bash)
```bash
bash install.sh       # install once
source ~/.bash_profile
shield help
```

## Files
- `dashboard/app.py` — Flask web dashboard backend
- `dashboard/templates/` — HTML pages (splash, setup, login, dashboard, usage)
- `dashboard/static/` — CSS + JS (terminal.js for WebSocket command streaming)
- `rockyshield.sh` — main 8-layer scanner (cross-platform)
- `monitor.sh` — real-time daemon (30s loop)
- `install.sh` — cross-platform installer
- `shield.bat` — Windows CMD/PowerShell launcher
- `shield.ps1` — PowerShell function wrapper
- `boot/rockyshield-boot` — auto-start boot script
- `tasker/shield-tasker` — Android Tasker bridge (Termux only)
- `widget/rockyshield-scan` — Termux:Widget shortcut (Termux only)

## User preferences
- Keep Termux/Linux support intact when adding new platforms
- Windows support via Git Bash (not WSL or PowerShell-native)
- Dashboard design: dark terminal aesthetic, JetBrains Mono, green (#00ff88) + blue (#00aaff) accent
- Target audience: beginners on Termux/WSL — keep everything simple and self-explanatory
