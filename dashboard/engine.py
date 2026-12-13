"""
ROCKY SHIELD v5 — Unified engine bridge
Connects monitor + scanner + dashboard into one threat system.
"""
from __future__ import annotations

import json
import os
import time
from datetime import datetime
from typing import Any


def shield_dir() -> str:
    return os.path.expanduser("~/.rocky-shield")


def ensure_dirs() -> None:
    base = shield_dir()
    for sub in ("logs", "baseline", "quarantine", "state"):
        os.makedirs(os.path.join(base, sub), exist_ok=True)


def _path(*parts: str) -> str:
    return os.path.join(shield_dir(), *parts)


def monitor_running() -> bool:
    pid_file = _path("monitor.pid")
    try:
        if not os.path.exists(pid_file):
            return False
        with open(pid_file) as f:
            pid = int(f.read().strip())
        os.kill(pid, 0)
        return True
    except Exception:
        return False


def autokill_on() -> bool:
    return os.path.exists(_path("autokill.enabled"))


def read_tail(path: str, n: int = 50) -> list[str]:
    try:
        if not os.path.exists(path):
            return []
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
        return [ln.rstrip("\n") for ln in lines[-n:] if ln.strip()]
    except Exception:
        return []


def recent_threat_events(limit: int = 40) -> list[dict[str, Any]]:
    """Parse structured JSONL threat events from the real-time monitor."""
    ensure_dirs()
    path = _path("logs", "threats.jsonl")
    events: list[dict[str, Any]] = []
    for line in read_tail(path, limit * 2):
        try:
            obj = json.loads(line)
            if isinstance(obj, dict):
                events.append(obj)
        except Exception:
            continue
    # Also surface classic kill log lines as events if JSONL is empty
    if not events:
        for line in read_tail(_path("logs", "kills.log"), limit):
            events.append({
                "ts": datetime.now().isoformat(timespec="seconds"),
                "severity": "high",
                "action": "killed" if "KILLED" in line.upper() else "detected",
                "category": "legacy",
                "summary": line,
                "source": "kills.log",
            })
        for line in read_tail(_path("logs", "alerts.log"), max(5, limit // 2)):
            if "[ALERT]" in line.upper() or "ALERT" in line.upper():
                events.append({
                    "ts": datetime.now().isoformat(timespec="seconds"),
                    "severity": "medium",
                    "action": "alert",
                    "category": "legacy",
                    "summary": line,
                    "source": "alerts.log",
                })
    return events[-limit:][::-1]


def recent_kill_count(minutes: int = 15) -> int:
    path = _path("logs", "kills.log")
    lines = read_tail(path, 200)
    return len(lines)


def threat_level() -> dict[str, Any]:
    """Compute live threat posture from monitor + logs + process hints."""
    events = recent_threat_events(30)
    critical = sum(1 for e in events if str(e.get("severity", "")).lower() == "critical")
    high = sum(1 for e in events if str(e.get("severity", "")).lower() == "high")
    medium = sum(1 for e in events if str(e.get("severity", "")).lower() == "medium")
    kills = recent_kill_count()

    score = min(100, critical * 35 + high * 18 + medium * 8 + min(kills, 10) * 3)
    if score >= 75:
        level = "CRITICAL"
    elif score >= 45:
        level = "HIGH"
    elif score >= 20:
        level = "MEDIUM"
    else:
        level = "LOW"

    return {
        "level": level,
        "score": score,
        "critical": critical,
        "high": high,
        "medium": medium,
        "recent_events": len(events),
        "monitor": monitor_running(),
        "autokill": autokill_on(),
        "armed": monitor_running() and autokill_on(),
    }


def system_posture() -> dict[str, Any]:
    ensure_dirs()
    tl = threat_level()
    return {
        "version": "5.0",
        "monitor": monitor_running(),
        "autokill": autokill_on(),
        "armed": tl["armed"],
        "threat": tl,
        "events": recent_threat_events(25),
        "kills_tail": read_tail(_path("logs", "kills.log"), 12),
        "alerts_tail": read_tail(_path("logs", "alerts.log"), 12),
        "realtime_tail": read_tail(_path("logs", "realtime.log"), 12),
        "timestamp": datetime.now().isoformat(timespec="seconds"),
    }


def append_threat_event(event: dict[str, Any]) -> None:
    ensure_dirs()
    path = _path("logs", "threats.jsonl")
    payload = dict(event)
    payload.setdefault("ts", datetime.now().isoformat(timespec="seconds"))
    try:
        with open(path, "a", encoding="utf-8") as f:
            f.write(json.dumps(payload, ensure_ascii=False) + "\n")
    except Exception:
        pass
