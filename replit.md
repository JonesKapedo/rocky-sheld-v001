# Rocky Shield

Cross-platform security monitor for detecting and killing malware, reverse shells, crypto miners, and suspicious activity.

## Platforms
- **Android/Termux** (original target)
- **Linux** (native)
- **Windows** — via Git Bash (added in this session)

## How to run

### On Replit / Linux
```bash
bash rockyshield.sh          # full scan
bash rockyshield.sh quick    # quick scan (process + network)
bash rockyshield.sh help     # all commands
```

### On Windows (Git Bash)
```bash
bash install.sh       # install once
source ~/.bash_profile
shield help
```

Or from CMD/PowerShell after adding `shield.bat` to PATH:
```
shield help
shield quick
shield start
```

## Files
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
