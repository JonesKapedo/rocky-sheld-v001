"""
ROCKY SHIELD — Malware intelligence layer
YARA rules (when libyara present) + offline string heuristics + hash/name reputation.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
from datetime import datetime
from typing import Any

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RULES_DIR = os.path.join(REPO_ROOT, "rules")
YARA_PATH = os.path.join(RULES_DIR, "rocky_malware.yar")
REP_PATH = os.path.join(RULES_DIR, "reputation_hashes.json")

# Offline mirrors of high-signal YARA strings (no libyara required)
HEURISTICS = [
    {"id": "RS_ReverseShell_Bash", "severity": "critical", "category": "reverse_shell",
     "patterns": [r"/dev/tcp/", r"bash\s+-i", r"0>&1"]},
    {"id": "RS_ReverseShell_Netcat", "severity": "critical", "category": "reverse_shell",
     "patterns": [r"nc\s+-e", r"ncat\s+-e", r"nc\.traditional"]},
    {"id": "RS_CryptoMiner", "severity": "critical", "category": "miner",
     "patterns": [r"xmrig", r"stratum\+tcp", r"cryptonight", r"kdevtmpfsi", r"kinsing", r"minerd"]},
    {"id": "RS_Metasploit_Payload", "severity": "critical", "category": "rat",
     "patterns": [r"meterpreter", r"msfvenom", r"stdapi_"]},
    {"id": "RS_PowerShell_Downloader", "severity": "high", "category": "downloader",
     "patterns": [r"Invoke-Expression", r"\bIEX\b", r"DownloadString", r"FromBase64String"]},
    {"id": "RS_CurlPipeBash", "severity": "high", "category": "dropper",
     "patterns": [r"curl\s+.*\|\s*(bash|sh)", r"wget\s+.*\|\s*(bash|sh)"]},
    {"id": "RS_CobaltStrike_Beacon", "severity": "critical", "category": "c2",
     "patterns": [r"beacon\.dll", r"cobaltstrike"]},
]

_yara_rules = None
_rep_db: dict[str, Any] | None = None


def _load_reputation() -> dict[str, Any]:
    global _rep_db
    if _rep_db is not None:
        return _rep_db
    try:
        with open(REP_PATH, "r", encoding="utf-8") as f:
            _rep_db = json.load(f)
    except Exception:
        _rep_db = {"hashes": {}, "name_hints": {}}
    return _rep_db


def _load_yara():
    global _yara_rules
    if _yara_rules is not None:
        return _yara_rules
    try:
        import yara  # type: ignore
        if os.path.isfile(YARA_PATH):
            _yara_rules = yara.compile(filepath=YARA_PATH)
            return _yara_rules
    except Exception:
        pass
    _yara_rules = False
    return _yara_rules


def sha256_file(path: str, max_bytes: int = 32 * 1024 * 1024) -> str | None:
    try:
        h = hashlib.sha256()
        total = 0
        with open(path, "rb") as f:
            while True:
                chunk = f.read(1024 * 1024)
                if not chunk:
                    break
                total += len(chunk)
                if total > max_bytes:
                    return None
                h.update(chunk)
        return h.hexdigest()
    except Exception:
        return None


def check_hash_reputation(sha256: str) -> dict[str, Any] | None:
    db = _load_reputation()
    entry = (db.get("hashes") or {}).get(sha256.lower())
    if not entry:
        return None
    return {
        "type": "hash_reputation",
        "sha256": sha256.lower(),
        "name": entry.get("name"),
        "severity": entry.get("severity", "high"),
        "family": entry.get("family"),
        "action": entry.get("action", "report"),
    }


def check_name_reputation(name: str) -> dict[str, Any] | None:
    if not name:
        return None
    db = _load_reputation()
    hints = db.get("name_hints") or {}
    key = name.lower().strip()
    # exact or substring key match
    for hint, meta in hints.items():
        if key == hint or hint in key:
            return {
                "type": "name_reputation",
                "name": name,
                "matched": hint,
                "severity": meta.get("severity", "high"),
                "family": meta.get("family"),
            }
    return None


def scan_bytes_heuristics(data: bytes, label: str = "buffer") -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    try:
        text = data.decode("utf-8", errors="ignore")
    except Exception:
        text = ""
    # YARA path
    rules = _load_yara()
    if rules:
        try:
            matches = rules.match(data=data)
            for m in matches:
                meta = m.meta or {}
                findings.append({
                    "type": "yara",
                    "rule": m.rule,
                    "severity": meta.get("severity", "high"),
                    "category": meta.get("category", "malware"),
                    "description": meta.get("description", m.rule),
                    "target": label,
                })
        except Exception:
            pass
    # Offline heuristics
    for rule in HEURISTICS:
        hits = 0
        for pat in rule["patterns"]:
            if re.search(pat, text, re.IGNORECASE):
                hits += 1
        need = 1 if rule["id"] in ("RS_CryptoMiner", "RS_Metasploit_Payload", "RS_CobaltStrike_Beacon") else min(2, len(rule["patterns"]))
        if hits >= need:
            # avoid dup if yara already reported same id
            if any(f.get("rule") == rule["id"] for f in findings):
                continue
            findings.append({
                "type": "heuristic",
                "rule": rule["id"],
                "severity": rule["severity"],
                "category": rule["category"],
                "description": rule["id"],
                "target": label,
                "hits": hits,
            })
    return findings


def scan_file(path: str) -> dict[str, Any]:
    result: dict[str, Any] = {
        "path": path,
        "exists": os.path.isfile(path),
        "sha256": None,
        "reputation": None,
        "findings": [],
        "timestamp": datetime.now().isoformat(timespec="seconds"),
    }
    if not result["exists"]:
        return result
    digest = sha256_file(path)
    result["sha256"] = digest
    if digest:
        result["reputation"] = check_hash_reputation(digest)
    try:
        with open(path, "rb") as f:
            data = f.read(2 * 1024 * 1024)
        result["findings"] = scan_bytes_heuristics(data, label=path)
    except Exception as e:
        result["error"] = str(e)
    # name reputation on basename
    name_hit = check_name_reputation(os.path.basename(path))
    if name_hit:
        result["findings"].append(name_hit)
    return result


def scan_paths(paths: list[str], limit: int = 40) -> dict[str, Any]:
    hits = []
    scanned = 0
    for p in paths[: max(1, limit)]:
        scanned += 1
        r = scan_file(p)
        if r.get("reputation") or r.get("findings"):
            hits.append(r)
    return {
        "scanned": scanned,
        "hits": hits,
        "yara_engine": bool(_load_yara()),
        "timestamp": datetime.now().isoformat(timespec="seconds"),
    }


def intel_status() -> dict[str, Any]:
    db = _load_reputation()
    return {
        "yara_available": bool(_load_yara()),
        "yara_rules_path": YARA_PATH if os.path.isfile(YARA_PATH) else None,
        "reputation_hashes": len((db.get("hashes") or {})),
        "name_hints": len((db.get("name_hints") or {})),
        "heuristic_rules": len(HEURISTICS),
    }
