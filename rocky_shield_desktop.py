#!/usr/bin/env python3
"""Launch Rocky Shield desktop window (WebKit/GTK) with the local Flask UI."""
from __future__ import annotations

import os
import socket
import sys
import threading
import time
from pathlib import Path


def _repo_root() -> Path:
    return Path(__file__).resolve().parent


def _wait_for_port(host: str, port: int, timeout: float = 20.0) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            with socket.create_connection((host, port), timeout=0.5):
                return True
        except OSError:
            time.sleep(0.2)
    return False


def main() -> int:
    root = _repo_root()
    dashboard_dir = root / "dashboard"
    if not dashboard_dir.is_dir():
        print(f"Missing {dashboard_dir}", file=sys.stderr)
        return 1

    os.environ["ROCKY_SHIELD_SKIP_AUTH"] = "1"
    os.chdir(dashboard_dir)

    # Import after chdir so relative paths in app still resolve as before
    sys.path.insert(0, str(dashboard_dir))
    from app import app, socketio, init_db  # noqa: E402

    init_db()
    host = "127.0.0.1"
    port = int(os.environ.get("PORT", "5000"))
    url = f"http://{host}:{port}/splash"

    def run_server() -> None:
        socketio.run(
            app,
            host=host,
            port=port,
            debug=False,
            allow_unsafe_werkzeug=True,
            log_output=False,
        )

    t = threading.Thread(target=run_server, daemon=True)
    t.start()

    if not _wait_for_port(host, port):
        print("Timed out waiting for local server.", file=sys.stderr)
        return 1

    try:
        import webview  # type: ignore
    except ImportError:
        print("pywebview not installed. Install with: pip install pywebview", file=sys.stderr)
        return 1

    webview.create_window(
        "Rocky Shield",
        url,
        width=1440,
        height=920,
        min_size=(1024, 680),
        resizable=True,
        background_color="#050508",
    )
    webview.start()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
