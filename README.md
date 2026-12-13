# ROCKY SHIELD v5 — Command Center Edition

**Real-time threat elimination. Unified malware sweeps. Modern command-center UI.**

Auto-killing security system for **Linux (Termux & native)** and **Windows (Git Bash)**. Detects, reports, and eliminates malware, reverse shells, crypto miners, C2 traffic, and persistence implants.

## What changed in v5

- **Faster real-time monitor** (default **5s** loop, was 30s)
- **Structured threat events** written to `~/.rocky-shield/logs/threats.jsonl`
- **Unified engine bridge** (`dashboard/engine.py`) shared by monitor + UI
- **Live Command Center UI** with threat feed, posture pills, and sweep actions
- **Whitelist-aware kills** (respects `authorized.list`)
- **Dashboard APIs**: `/api/posture`, `/api/threats`, `/api/threat_level`

## Platform Support

| Feature | Termux (Android) | Linux | Windows (Git Bash) |
|---|---|---|---|
| Process audit | ✓ | ✓ | ✓ (tasklist) |
| Network monitor | ✓ (ss) | ✓ (ss/netstat) | ✓ (netstat) |
| Package audit | ✓ (dpkg) | ✓ (dpkg/rpm/pacman) | ✓ (winget/wmic) |
| File integrity | ✓ | ✓ | ✓ (.exe/.dll) |
| Persistence check | ✓ | ✓ | ✓ |
| Auto-kill | ✓ | ✓ | ✓ |
| Live dashboard feed | ✓ | ✓ | ✓ |

## 8-Layer Malware Sweep

1. Package Audit
2. Network Monitor (listeners + C2 ports)
3. Process Audit (attack tools / shells / miners)
4. Persistence Scan
5. File Integrity (SHA-256 baseline)
6. Permission Audit
7. Script package audit (pip/npm)
8. Suspicious file patterns

## Install

```bash
git clone https://github.com/JonesKapedo/rocky-sheld-v001
cd rocky-sheld-v001
bash install.sh
source ~/.bashrc   # or ~/.bash_profile on Git Bash
```

### Dashboard

```bash
# from repo root
bash run_gui.sh
# open http://127.0.0.1:5000
```

## Core operator flow

```bash
shield start          # arm real-time monitor
shield autokill on    # eliminate on detection
shield quick          # fast process/network sweep
shield                # full 8-layer malware sweep
shield status
shield logs
```

**Recommended production posture:** Monitor ON + Auto-kill ARMED + periodic full sweeps.

## Architecture

```
~/.rocky-shield/
├── rockyshield.sh
├── monitor.sh              # v5 realtime daemon
├── authorized.list
├── autokill.enabled
├── logs/
│   ├── threats.jsonl       # structured live events (UI feed)
│   ├── kills.log
│   ├── alerts.log
│   └── realtime.log
├── quarantine/
└── baseline/

dashboard/
├── engine.py               # unified posture + threat parsing
├── hooks_v5.py             # /api/posture etc.
├── wsgi_v5.py              # app entrypoint
└── static/css/command_center.css
```

## Safety

- Auto-kill defaults **OFF** until you arm it.
- Whitelist tools with `shield authorize <name>`.
- Review `kills.log` / Command Center threat feed for false positives.
- Restore quarantined files with `shield restore <file>`.

## License

MIT — Build it, break it, improve it.
