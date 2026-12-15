#!/usr/bin/env python3
"""Rocky Shield creative standalone desktop Y-widget (HTML energy design)."""
from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
import threading
import time
import webbrowser
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

SHIELD_DIR = Path(os.environ.get("SHIELD_DIR", Path.home() / ".rocky-shield"))
HERE = Path(__file__).resolve().parent
REPO = HERE.parent
HTML_FILE = HERE / "y_core.html"
PORT = int(os.environ.get("ROCKY_WIDGET_PORT", "5055"))

_window = None
_topmost = True
_httpd = None


def resolve_shield() -> Path:
    for p in (SHIELD_DIR / "rockyshield.sh", REPO / "rockyshield.sh"):
        if p.is_file():
            return p
    return SHIELD_DIR / "rockyshield.sh"


def monitor_on() -> bool:
    pid_file = SHIELD_DIR / "monitor.pid"
    try:
        if not pid_file.is_file():
            return False
        pid = int(pid_file.read_text().strip())
        os.kill(pid, 0)
        return True
    except Exception:
        return False


def autokill_on() -> bool:
    return (SHIELD_DIR / "autokill.enabled").is_file()


def kill_count() -> int:
    p = SHIELD_DIR / "logs" / "kills.log"
    try:
        return sum(1 for _ in p.open("r", encoding="utf-8", errors="ignore"))
    except Exception:
        return 0


def threat_bits():
    p = SHIELD_DIR / "logs" / "threats.jsonl"
    crit = high = 0
    try:
        for ln in p.read_text(encoding="utf-8", errors="ignore").splitlines()[-40:]:
            if '"severity": "critical"' in ln:
                crit += 1
            elif '"severity": "high"' in ln:
                high += 1
    except Exception:
        pass
    score = min(100, crit * 35 + high * 18)
    if score >= 75:
        level = "CRITICAL"
    elif score >= 45:
        level = "HIGH"
    elif score >= 20:
        level = "MEDIUM"
    else:
        level = "LOW"
    return score, level


def run_shield(args):
    script = resolve_shield()
    if not script.is_file():
        return
    try:
        subprocess.Popen(
            ["bash", str(script), *args],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
            cwd=str(script.parent),
        )
    except Exception:
        pass


def state_payload():
    score, level = threat_bits()
    health = max(0, min(100, 100 - score))
    return {
        "monitor": monitor_on(),
        "autokill": autokill_on(),
        "kills": kill_count(),
        "health": health,
        "threat_score": score,
        "threat_level": level,
        "ts": datetime.now().isoformat(timespec="seconds"),
    }


def do_action(name: str) -> str:
    name = (name or "").strip().lower()
    if name == "quick":
        run_shield(["quick"])
        return "Quick scan launched"
    if name == "start":
        run_shield(["start"])
        return "Monitor starting"
    if name == "stop":
        run_shield(["stop"])
        return "Monitor stopping"
    if name == "autokill_on":
        run_shield(["autokill", "on"])
        return "Auto-kill armed"
    if name == "autokill_off":
        run_shield(["autokill", "off"])
        return "Auto-kill disarmed"
    if name == "respond":
        if not monitor_on():
            run_shield(["start"])
        if not autokill_on():
            run_shield(["autokill", "on"])
        run_shield(["quick"])
        return "Responding to degraded health"
    return "Unknown action"


def _shutdown():
    time.sleep(0.2)
    global _httpd, _window
    try:
        if _window is not None:
            _window.destroy()
    except Exception:
        pass
    try:
        if _httpd is not None:
            _httpd.shutdown()
    except Exception:
        pass
    os._exit(0)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        return

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")

    def _json(self, code, obj):
        data = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self._cors()
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_OPTIONS(self):
        self.send_response(204)
        self._cors()
        self.end_headers()

    def do_GET(self):
        path = urlparse(self.path).path
        if path in ("/", "/index.html", "/widget"):
            raw = HTML_FILE.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)
            return
        if path == "/state":
            self._json(200, state_payload())
            return
        self._json(404, {"error": "not found"})

    def do_POST(self):
        global _topmost, _window
        path = urlparse(self.path).path
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else b"{}"
        try:
            payload = json.loads(body.decode("utf-8") or "{}")
        except Exception:
            payload = {}
        if path == "/action":
            msg = do_action(str(payload.get("action") or ""))
            self._json(200, {"ok": True, "message": msg})
            return
        if path == "/quit":
            self._json(200, {"ok": True})
            threading.Thread(target=_shutdown, daemon=True).start()
            return
        if path == "/pin":
            _topmost = not _topmost
            try:
                if _window is not None:
                    _window.on_top = _topmost
            except Exception:
                pass
            self._json(200, {"ok": True, "topmost": _topmost})
            return
        if path == "/minimize":
            try:
                if _window is not None:
                    _window.minimize()
            except Exception:
                pass
            self._json(200, {"ok": True})
            return
        self._json(404, {"error": "not found"})


def port_free(port):
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        try:
            s.bind(("127.0.0.1", port))
            return True
        except OSError:
            return False


def pick_port():
    global PORT
    if port_free(PORT):
        return PORT
    for p in range(5055, 5080):
        if port_free(p):
            PORT = p
            return p
    raise RuntimeError("No free port")


def start_server():
    global _httpd
    port = pick_port()
    _httpd = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    threading.Thread(target=_httpd.serve_forever, daemon=True).start()
    return f"http://127.0.0.1:{port}/"


def _which(name):
    from shutil import which
    return which(name)


def open_window(url):
    global _window
    try:
        import webview
        _window = webview.create_window(
            "Rocky Shield Y-Core",
            url,
            width=420,
            height=480,
            resizable=False,
            frameless=True,
            easy_drag=True,
            on_top=True,
            background_color="#050505",
        )
        webview.start()
        return 0
    except ImportError:
        pass
    except Exception as e:
        print(f"pywebview failed ({e}); trying browser app mode", file=sys.stderr)

    for bin_name in (
        "chromium-browser", "chromium", "google-chrome",
        "google-chrome-stable", "microsoft-edge", "brave-browser",
    ):
        path = _which(bin_name)
        if path:
            try:
                subprocess.Popen(
                    [path, f"--app={url}", "--new-window", "--window-size=420,480"],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
                print("Chromium app window opened. Ctrl+C stops the widget server.")
                try:
                    while True:
                        time.sleep(1)
                except KeyboardInterrupt:
                    return 0
            except Exception:
                continue

    webbrowser.open(url)
    print(f"Opened {url}")
    print("For a true frameless popup: pip install --user pywebview")
    try:
        while True:
            time.sleep(1)
    except KeyboardInterrupt:
        return 0


def main():
    if not HTML_FILE.is_file():
        print(f"Missing {HTML_FILE}", file=sys.stderr)
        return 1
    SHIELD_DIR.mkdir(parents=True, exist_ok=True)
    (SHIELD_DIR / "logs").mkdir(exist_ok=True)
    if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
        print("No graphical display. Termux: bash widget/install_termux_widget.sh", file=sys.stderr)
        return 1
    url = start_server()
    print(f"Y-core widget at {url}")
    return open_window(url)


if __name__ == "__main__":
    raise SystemExit(main())
