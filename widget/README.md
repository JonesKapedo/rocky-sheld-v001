# Rocky Shield — Widget pack

Cross-platform control surface for **Termux**, **Ubuntu**, and **WSL**.

## What you get

### 1. Dashboard Y-core widget (all platforms)
When the GUI is running (`bash run_gui.sh`), open:

- Command Center: embeds the **Y-formation** widget
- Standalone: `http://127.0.0.1:5000/widget`

Layout (Y posture):

```
  [Quick Scan]                 [ARM Autokill]
                 \             /
                  \           /
                   [ Monitor ]
                        |
                 [System Health]
```

- **Nerves** (Y lines) animate when monitor is ON, idle when OFF
- **Energy arcs** form a shield silhouette around the nodes
- **System Health** = `100 − threat score` (tap when low to auto-respond)

### 2. Termux:Widget (Android home screen)
Install [Termux:Widget](https://github.com/termux/termux-widget) from **F-Droid** (same source as Termux).

```bash
bash widget/install_termux_widget.sh
```

This copies scripts into `~/.shortcuts/`:

| Shortcut | Action |
|----------|--------|
| `RS-Quick-Scan` | `shield quick` |
| `RS-Autokill-Toggle` | arm / disarm auto-kill |
| `RS-Monitor-Toggle` | start / stop realtime agent |
| `RS-System-Health` | print health + threat summary |

Then: long-press home screen → **Widgets** → **Termux:Widget** → pick a script.

### 3. Ubuntu / WSL desktop launcher
```bash
bash widget/install_desktop_launcher.sh
```
Adds `~/.local/share/applications/rocky-shield-widget.desktop` that opens the browser widget page (GUI must be running).

WSL tip: start the dashboard, then open the Windows browser at `http://127.0.0.1:5000/widget`.
