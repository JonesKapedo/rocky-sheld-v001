#!/usr/bin/env python3
"""
ROCKY SHIELD — Native real-time agent (psutil + filesystem watch)
Replaces pure bash polling when Python is available.
"""
from __future__ import annotations

import json
import os
import re
import signal
import sys
import time
from datetime import datetime
from pathlib import Path
from typing import Any

try:
    import psutil
except ImportError:
    print("psutil required: pip install psutil", file=sys.stderr)
    sys.exit(1)

# Optional inotify-style watcher
try:
    from watchdog.observers import Observer
    from watchdog.events import FileSystemEventHandler
    HAS_WATCHDOG = True
except Exception:
    HAS_WATCHDOG = False
    Observer = None  # type: ignore
    FileSystemEventHandler = object  # type: ignore

SHIELD_DIR = Path(os.environ.get("SHIELD_DIR", Path.home() / ".rocky-shield"))
LOG_DIR = SHIELD_DIR / "logs"
QUAR_DIR = SHIELD_DIR / "quarantine"
STATE_DIR = SHIELD_DIR / "state"
PID_FILE = SHIELD_DIR / "monitor.pid"
AUTO_KILL_FILE = SHIELD_DIR / "autokill.enabled"
AUTH_LIST = SHIELD_DIR / "authorized.list"
THREAT_JSONL = LOG_DIR / "threats.jsonl"
KILL_LOG = LOG_DIR / "kills.log"
ALERT_LOG = LOG_DIR / "alerts.log"
REALTIME_LOG = LOG_DIR / "realtime.log"

INTERVAL = float(os.environ.get("ROCKY_SHIELD_INTERVAL", "3"))
C2_PORTS = {4444, 5555, 6666, 7777, 8888, 9999, 1337, 31337, 12345, 54321}

SUSPICIOUS_NAME = re.compile(
    r"(xmrig|minerd|stratum|cpuminer|ccminer|ethminer|nicehash|kdevtmpfsi|kinsing|"
    r"meterpreter|mimikatz|msfconsole|msfvenom|sqlmap|hydra|nmap|aircrack|"
    r"ettercap|hashcat|john|slowloris|hping3|arpspoof|dsniff|reaver|wifite|"
    r"cobalt|beacon|sliver|havoc|proxychains|nc\.exe|ncat|netcat)",
    re.I,
)
REVERSE_CMD = re.compile(
    r"(/dev/tcp|/dev/udp|bash\s+-i|sh\s+-i|nc\s+-e|ncat\s+-e|socat\s+.+exec|"
    r"python[\d.]*\s+-c\s+.*socket|perl\s+-e\s+.*socket|php\s+-r\s+.*fsockopen|"
    r"Invoke-Expression|IEX\s|DownloadString|FromBase64String)",
    re.I,
)
PROFILE_BAD = re.compile(
    r"(curl\s+.*\|\s*(bash|sh)|wget\s+.*\|\s*(bash|sh)|/dev/tcp|nc\s+-e|"
    r"Invoke-Expression.*http|IEX\s.*http|powershell.*-enc)",
    re.I,
)

_running = True
_seen_pids: set[int] = set()
_seen_listeners: set[str] = set()


def ensure_dirs() -> None:
    for d in (LOG_DIR, QUAR_DIR, STATE_DIR):
        d.mkdir(parents=True, exist_ok=True)


def now() -> str:
    return datetime.now().isoformat(timespec="seconds")


def log(msg: str) -> None:
    line = f"[{datetime.now().strftime('%Y-%m-%d %H:%M:%S')}] {msg}\n"
    try:
        with REALTIME_LOG.open("a", encoding="utf-8") as f:
            f.write(line)
    except Exception:
        pass


def emit_event(
    severity: str,
    action: str,
    category: str,
    summary: str,
    pid: str | int = "",
    name: str = "",
) -> None:
    payload = {
        "ts": now(),
        "severity": severity,
        "action": action,
        "category": category,
        "summary": summary,
        "pid": str(pid) if pid != "" else "",
        "name": name,
        "source": "python-agent",
    }
    try:
        with THREAT_JSONL.open("a", encoding="utf-8") as f:
            f.write(json.dumps(payload, ensure_ascii=False) + "\n")
        # bound file
        if THREAT_JSONL.stat().st_size > 2_000_000:
            lines = THREAT_JSONL.read_text(encoding="utf-8", errors="replace").splitlines()[-1200:]
            THREAT_JSONL.write_text("\n".join(lines) + "\n", encoding="utf-8")
    except Exception:
        pass


def autokill_on() -> bool:
    return AUTO_KILL_FILE.exists()


def is_authorized(name: str) -> bool:
    if not name or not AUTH_LIST.exists():
        return False
    try:
        text = AUTH_LIST.read_text(encoding="utf-8", errors="replace").lower()
        return name.lower() in text
    except Exception:
        return False


def alert(msg: str) -> None:
    try:
        with ALERT_LOG.open("a", encoding="utf-8") as f:
            f.write(f"[{datetime.now().strftime('%H:%M:%S')}] [ALERT] {msg}\n")
    except Exception:
        pass


def record_kill(msg: str) -> None:
    try:
        with KILL_LOG.open("a", encoding="utf-8") as f:
            f.write(f"[{datetime.now().strftime('%H:%M:%S')}] {msg}\n")
    except Exception:
        pass


def kill_pid(pid: int, name: str, reason: str, severity: str = "high") -> None:
    if pid in (0, 1, os.getpid()):
        return
    if is_authorized(name):
        log(f"SKIP authorized: {name} ({pid})")
        return
    if autokill_on():
        try:
            p = psutil.Process(pid)
            p.terminate()
            try:
                p.wait(timeout=0.8)
            except psutil.TimeoutExpired:
                p.kill()
            log(f"KILLED {pid} ({name}) — {reason}")
            record_kill(f"KILLED {pid} ({name}) — {reason}")
            alert(f"Eliminated {name} ({pid}): {reason}")
            emit_event(severity, "killed", "process", reason, pid, name)
        except (psutil.NoSuchProcess, psutil.AccessDenied) as e:
            log(f"kill failed {pid}: {e}")
            emit_event(severity, "detected", "process", f"{reason} (kill failed)", pid, name)
    else:
        log(f"DETECT {pid} ({name}) — {reason} (auto-kill off)")
        alert(f"Detected {name} ({pid}): {reason}")
        emit_event(severity, "detected", "process", reason, pid, name)


def scan_processes() -> None:
    for proc in psutil.process_iter(["pid", "name", "cmdline"]):
        try:
            info = proc.info
            pid = int(info.get("pid") or 0)
            name = info.get("name") or ""
            cmd = " ".join(info.get("cmdline") or [])
            blob = f"{name} {cmd}"
            if SUSPICIOUS_NAME.search(blob):
                kill_pid(pid, name, "Known malicious / dual-use tool", "high")
            elif REVERSE_CMD.search(cmd):
                kill_pid(pid, name, "Reverse shell / remote control pattern", "critical")
        except (psutil.NoSuchProcess, psutil.AccessDenied, psutil.ZombieProcess):
            continue


def scan_network() -> None:
    try:
        conns = psutil.net_connections(kind="inet")
    except (psutil.AccessDenied, Exception):
        return
    for c in conns:
        try:
            status = str(c.status or "")
            pid = c.pid or 0
            laddr = c.laddr
            raddr = c.raddr
            lport = getattr(laddr, "port", None) if laddr else None
            lip = getattr(laddr, "ip", "") if laddr else ""
            rport = getattr(raddr, "port", None) if raddr else None

            if status.upper() == "LISTEN" and lip not in ("127.0.0.1", "::1"):
                key = f"{lip}:{lport}"
                if key not in _seen_listeners:
                    _seen_listeners.add(key)
                    emit_event("high", "detected", "network", f"External listener {key}", pid, "listener")
                    if pid:
                        kill_pid(pid, "listener", f"New external listener on {key}", "high")

            if status.upper() == "ESTABLISHED" and rport in C2_PORTS:
                kill_pid(pid, "c2-connection", f"Suspicious outbound port {rport}", "critical")
        except Exception:
            continue


def quarantine_file(path: Path, reason: str) -> None:
    try:
        if not path.is_file():
            return
        dest = QUAR_DIR / f"{path.name}.{int(time.time())}"
        data = path.read_bytes()
        dest.write_bytes(data)
        try:
            os.chmod(dest, 0o000)
        except Exception:
            pass
        try:
            path.unlink()
        except Exception:
            pass
        record_kill(f"QUARANTINED {path} → {dest} ({reason})")
        emit_event("critical", "quarantined", "persistence", f"{reason}: {path}", name=str(path))
        alert(f"Quarantined {path}: {reason}")
    except Exception as e:
        log(f"quarantine failed {path}: {e}")


def check_profile_file(path: Path) -> None:
    try:
        if not path.is_file():
            return
        text = path.read_text(encoding="utf-8", errors="ignore")
        if PROFILE_BAD.search(text):
            quarantine_file(path, "Malicious profile injection")
    except Exception:
        pass


def profile_paths() -> list[Path]:
    home = Path.home()
    paths = [home / ".bashrc", home / ".zshrc", home / ".profile"]
    # Windows-ish
    docs = home / "Documents"
    paths.append(docs / "WindowsPowerShell" / "Microsoft.PowerShell_profile.ps1")
    paths.append(docs / "PowerShell" / "Microsoft.PowerShell_profile.ps1")
    termux_boot = home / ".termux" / "boot"
    if termux_boot.is_dir():
        paths.extend([p for p in termux_boot.iterdir() if p.is_file()])
    return paths


class ProfileHandler(FileSystemEventHandler):  # type: ignore[misc]
    def on_modified(self, event):  # noqa: N802
        if getattr(event, "is_directory", False):
            return
        path = Path(getattr(event, "src_path", ""))
        if path.name in (".bashrc", ".zshrc", ".profile") or path.suffix in (".ps1", ".sh"):
            check_profile_file(path)

    def on_created(self, event):  # noqa: N802
        self.on_modified(event)


def start_watchers() -> Any:
    if not HAS_WATCHDOG:
        log("watchdog not installed — using mtime polling for profiles")
        return None
    observer = Observer()
    handler = ProfileHandler()
    home = Path.home()
    for d in {home, home / ".termux" / "boot", home / "Documents" / "WindowsPowerShell", home / "Documents" / "PowerShell"}:
        if d.is_dir():
            try:
                observer.schedule(handler, str(d), recursive=False)
            except Exception:
                pass
    observer.daemon = True
    observer.start()
    log("filesystem watcher active (watchdog/inotify-style)")
    return observer


def poll_profiles() -> None:
    for p in profile_paths():
        check_profile_file(p)


def handle_signal(signum, frame):  # noqa: ARG001
    global _running
    _running = False
    log(f"signal {signum} — shutting down")


def write_pid() -> None:
    PID_FILE.write_text(str(os.getpid()), encoding="utf-8")


def main() -> int:
    ensure_dirs()
    write_pid()
    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    observer = start_watchers()
    log(f"Python realtime agent started (pid={os.getpid()}, interval={INTERVAL}s, autokill={autokill_on()}, watchdog={HAS_WATCHDOG})")
    emit_event("info", "started", "system", f"Python agent online (interval {INTERVAL}s)")

    profile_tick = 0
    try:
        while _running:
            scan_processes()
            scan_network()
            profile_tick += 1
            if not HAS_WATCHDOG or profile_tick % 5 == 0:
                poll_profiles()
            time.sleep(INTERVAL)
    finally:
        if observer is not None:
            try:
                observer.stop()
                observer.join(timeout=2)
            except Exception:
                pass
        try:
            if PID_FILE.exists() and PID_FILE.read_text().strip() == str(os.getpid()):
                PID_FILE.unlink()
        except Exception:
            pass
        emit_event("info", "stopped", "system", "Python agent stopped")
        log("Python realtime agent stopped")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
