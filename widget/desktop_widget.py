#!/usr/bin/env python3
"""
ROCKY SHIELD — Standalone desktop Y-widget (popup)

Always-on-top floating control surface. Does NOT open the full dashboard.
Runs Quick Scan / Autokill / Monitor / Health against local shield scripts.

Works on: Ubuntu native, WSL2+WSLg, most Linux desktops.
Termux: use Termux:Widget scripts instead (no X11 required).

Usage:
  python3 widget/desktop_widget.py
  # or: bash widget/run_desktop_widget.sh
"""
from __future__ import annotations

import os
import subprocess
import sys
import threading
from pathlib import Path

try:
    import tkinter as tk
    from tkinter import font as tkfont
except ImportError:
    print("tkinter is required. On Ubuntu/Debian: sudo apt install python3-tk", file=sys.stderr)
    sys.exit(1)

SHIELD_DIR = Path(os.environ.get("SHIELD_DIR", Path.home() / ".rocky-shield"))
REPO = Path(__file__).resolve().parent.parent

BG = "#070707"
PANEL = "#0e0e0e"
GOLD = "#d4af37"
GOLD_DIM = "#8a6d2e"
GREEN = "#00ff88"
RED = "#ff4d6a"
MUTED = "#6a6a6a"
WHITE = "#e8e8e8"


def resolve_shield() -> Path:
    for p in (
        SHIELD_DIR / "rockyshield.sh",
        REPO / "rockyshield.sh",
    ):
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


def threat_score() -> int:
    p = SHIELD_DIR / "logs" / "threats.jsonl"
    crit = high = 0
    try:
        lines = p.read_text(encoding="utf-8", errors="ignore").splitlines()[-40:]
        for ln in lines:
            if '"severity": "critical"' in ln:
                crit += 1
            elif '"severity": "high"' in ln:
                high += 1
    except Exception:
        pass
    return min(100, crit * 35 + high * 18)


def health_pct() -> int:
    return max(0, min(100, 100 - threat_score()))


def run_shield(args: list[str]) -> None:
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


class YWidget(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.title("Rocky Shield")
        self.configure(bg=BG)
        self.geometry("320x360+40+80")
        self.minsize(280, 320)
        self.resizable(False, False)

        # Always on top — desktop popup behaviour
        self.attributes("-topmost", True)
        try:
            self.attributes("-type", "dock")  # some WMs treat as dock/panel
        except tk.TclError:
            pass
        try:
            # Undecorated for widget feel; drag via title bar we draw
            self.overrideredirect(True)
        except tk.TclError:
            pass

        self._drag = {"x": 0, "y": 0}
        self._build()
        self.after(200, self.refresh)
        self.protocol("WM_DELETE_WINDOW", self.destroy)

    def _build(self) -> None:
        title_f = tkfont.Font(family="DejaVu Sans", size=8, weight="bold")
        small = tkfont.Font(family="DejaVu Sans Mono", size=7)
        meta_f = tkfont.Font(family="DejaVu Sans Mono", size=7)

        # Drag handle
        bar = tk.Frame(self, bg=PANEL, height=28)
        bar.pack(fill="x")
        bar.bind("<ButtonPress-1>", self._start_drag)
        bar.bind("<B1-Motion>", self._on_drag)

        lbl = tk.Label(
            bar, text="ROCKY  SHIELD  ·  Y-CORE",
            bg=PANEL, fg=GOLD, font=title_f,
        )
        lbl.pack(side="left", padx=10, pady=6)
        lbl.bind("<ButtonPress-1>", self._start_drag)
        lbl.bind("<B1-Motion>", self._on_drag)

        close = tk.Button(
            bar, text="×", bg=PANEL, fg=MUTED, bd=0, font=title_f,
            activebackground=PANEL, activeforeground=RED,
            command=self.destroy, cursor="hand2",
        )
        close.pack(side="right", padx=8)

        pin = tk.Button(
            bar, text="📌", bg=PANEL, fg=MUTED, bd=0, font=small,
            activebackground=PANEL, activeforeground=GOLD,
            command=self._toggle_topmost, cursor="hand2",
        )
        pin.pack(side="right")
        self._pin_btn = pin
        self._topmost = True

        body = tk.Frame(self, bg=BG)
        body.pack(fill="both", expand=True, padx=12, pady=8)

        # Canvas for Y nerves + energy
        self.canvas = tk.Canvas(body, width=290, height=260, bg=BG, highlightthickness=0)
        self.canvas.pack()
        self._draw_skeleton(live=False)

        # Buttons placed over canvas regions
        self.btn_scan = self._node_button(body, "QUICK SCAN", self.on_scan)
        self.btn_ak = self._node_button(body, "ARM AUTOKILL", self.on_autokill)
        self.btn_mon = self._node_button(body, "MONITOR", self.on_monitor, primary=True)
        self.btn_hp = self._node_button(body, "SYSTEM HEALTH", self.on_health)

        self.meta_scan = tk.Label(body, text="sweep", bg=BG, fg=MUTED, font=meta_f)
        self.meta_ak = tk.Label(body, text="—", bg=BG, fg=MUTED, font=meta_f)
        self.meta_mon = tk.Label(body, text="—", bg=BG, fg=MUTED, font=meta_f)
        self.meta_hp = tk.Label(body, text="—", bg=BG, fg=MUTED, font=meta_f)

        # Absolute-ish placement via place
        self.btn_scan.place(in_=self.canvas, x=8, y=18)
        self.meta_scan.place(in_=self.canvas, x=18, y=72)
        self.btn_ak.place(in_=self.canvas, x=175, y=18)
        self.meta_ak.place(in_=self.canvas, x=175, y=72)
        self.btn_mon.place(in_=self.canvas, x=95, y=100)
        self.meta_mon.place(in_=self.canvas, x=105, y=158)
        self.btn_hp.place(in_=self.canvas, x=85, y=185)
        self.meta_hp.place(in_=self.canvas, x=95, y=243)

        foot = tk.Label(
            self,
            text="standalone popup · no full UI",
            bg=BG, fg=MUTED, font=small,
        )
        foot.pack(pady=(0, 6))

        self.status = tk.Label(self, text="", bg=BG, fg=GOLD_DIM, font=small)
        self.status.pack(pady=(0, 8))

    def _node_button(self, parent, text, cmd, primary=False):
        return tk.Button(
            parent,
            text=text,
            command=cmd,
            bg="#141414",
            fg=GOLD if primary else WHITE,
            activebackground="#1c1c1c",
            activeforeground=GREEN,
            bd=1,
            relief="solid",
            highlightbackground=GOLD_DIM,
            highlightthickness=1,
            font=tkfont.Font(family="DejaVu Sans Mono", size=7, weight="bold"),
            padx=8,
            pady=10 if primary else 8,
            cursor="hand2",
        )

    def _draw_skeleton(self, live: bool) -> None:
        c = self.canvas
        c.delete("nerve")
        color = GREEN if live else "#3a3a3a"
        width = 2 if live else 1
        # Y: TL -> center, TR -> center, center -> bottom
        c.create_line(50, 55, 145, 125, fill=color, width=width, tags="nerve")
        c.create_line(240, 55, 145, 125, fill=color, width=width, tags="nerve")
        c.create_line(145, 125, 145, 210, fill=color, width=width, tags="nerve")
        # energy arcs (shield silhouette)
        arc_col = GOLD if live else "#2a2a2a"
        c.create_arc(40, 20, 250, 250, start=200, extent=140, style="arc",
                     outline=arc_col, width=1, tags="nerve")
        c.create_arc(55, 35, 235, 235, start=200, extent=140, style="arc",
                     outline=arc_col, width=1, tags="nerve")

    def _start_drag(self, event):
        self._drag["x"] = event.x_root - self.winfo_x()
        self._drag["y"] = event.y_root - self.winfo_y()

    def _on_drag(self, event):
        x = event.x_root - self._drag["x"]
        y = event.y_root - self._drag["y"]
        self.geometry(f"+{x}+{y}")

    def _toggle_topmost(self):
        self._topmost = not self._topmost
        self.attributes("-topmost", self._topmost)
        self._pin_btn.configure(fg=GOLD if self._topmost else MUTED)

    def _set_status(self, msg: str):
        self.status.configure(text=msg)

    def on_scan(self):
        self._set_status("Quick scan…")
        threading.Thread(target=lambda: run_shield(["quick"]), daemon=True).start()
        self.after(1500, self.refresh)

    def on_autokill(self):
        if autokill_on():
            self._set_status("Disarming auto-kill…")
            threading.Thread(target=lambda: run_shield(["autokill", "off"]), daemon=True).start()
        else:
            self._set_status("Arming auto-kill…")
            threading.Thread(target=lambda: run_shield(["autokill", "on"]), daemon=True).start()
        self.after(800, self.refresh)

    def on_monitor(self):
        if monitor_on():
            self._set_status("Stopping monitor…")
            threading.Thread(target=lambda: run_shield(["stop"]), daemon=True).start()
        else:
            self._set_status("Starting monitor…")
            threading.Thread(target=lambda: run_shield(["start"]), daemon=True).start()
        self.after(1000, self.refresh)

    def on_health(self):
        h = health_pct()
        if h < 100:
            self._set_status(f"Health {h}% — responding…")
            def respond():
                if not monitor_on():
                    run_shield(["start"])
                if not autokill_on():
                    run_shield(["autokill", "on"])
                run_shield(["quick"])
            threading.Thread(target=respond, daemon=True).start()
        else:
            self._set_status("Health 100% — clear")
        self.after(1200, self.refresh)

    def refresh(self):
        mon = monitor_on()
        ak = autokill_on()
        kills = kill_count()
        hp = health_pct()
        score = threat_score()

        self._draw_skeleton(live=mon)

        self.meta_mon.configure(
            text="MONITOR ON" if mon else "MONITOR OFF",
            fg=GREEN if mon else RED,
        )
        self.btn_mon.configure(fg=GREEN if mon else GOLD)

        self.meta_ak.configure(
            text=(f"ARMED · {kills}" if ak else f"DISARMED · {kills}"),
            fg=GREEN if ak else MUTED,
        )
        self.btn_ak.configure(fg=GREEN if ak else WHITE)

        if hp >= 85:
            hfg = GREEN
        elif hp >= 55:
            hfg = GOLD
        else:
            hfg = RED
        self.meta_hp.configure(text=f"{hp}%  threat:{score}", fg=hfg)

        self.after(4000, self.refresh)


def main() -> int:
    SHIELD_DIR.mkdir(parents=True, exist_ok=True)
    (SHIELD_DIR / "logs").mkdir(exist_ok=True)
    app = YWidget()
    app.mainloop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
