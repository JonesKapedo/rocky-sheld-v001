# Rocky Shield — Standalone desktop widget

A **floating always-on-top popup** for Quick Scan, ARM Autokill, Monitor start/stop, and System Health.

It does **not** open the full Command Center. It talks directly to `~/.rocky-shield/rockyshield.sh`.

```
  [Quick Scan]              [ARM Autokill]
           \                /
            \              /
             [  Monitor  ]
                   |
           [ System Health ]
```

Y-nerves light up when the monitor is running.

---

## Ubuntu / WSL (graphical)

```bash
# dependency
sudo apt install python3-tk

# run popup
bash widget/run_desktop_widget.sh

# optional: app menu + login autostart
bash widget/install_desktop_launcher.sh
```

**WSL2:** needs WSLg (Windows 11) or another X server so `DISPLAY` is set.

Pin stays on top by default (📌 in the title bar toggles it). Drag the title bar to move. × closes only the widget.

---

## Termux (no X11)

Use **Termux:Widget** home-screen shortcuts (same four actions):

```bash
bash widget/install_termux_widget.sh
```

Install Termux:Widget from F-Droid, add the widget, pick `RS-*` scripts.

---

## Privileges

- The **popup itself** only needs a normal user graphical session (always-on-top does not require root).
- **Monitor / auto-kill / scan** use your existing `shield` scripts under `~/.rocky-shield/`.
- If you want stronger process control, run scans/monitor with whatever elevation you already use for Rocky Shield — the widget only invokes those same commands.

---

## Not in the dashboard

The full web UI no longer embeds this widget. Full UI: `bash run_gui.sh`.  
Popup only: `bash widget/run_desktop_widget.sh`.
