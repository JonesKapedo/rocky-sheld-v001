#!/usr/bin/env bash
# Rocky Shield Launcher - Detects installation type and launches appropriately

set -e

# Detect if running as snap
if [ -n "$SNAP" ]; then
    # Running as snap
    exec "$SNAP/bin/gui-wrapper"
fi

# Detect if in a Python virtual environment
if [ -d "venv" ] && [ -f "venv/bin/activate" ]; then
    source venv/bin/activate
fi

# Check if rocky_shield_desktop.py exists
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/rocky_shield_desktop.py" ]; then
    cd "$SCRIPT_DIR"
    exec python3 rocky_shield_desktop.py
else
    # Fallback to old launch_gui.sh
    if [ -f "$SCRIPT_DIR/launch_gui.sh" ]; then
        exec bash "$SCRIPT_DIR/launch_gui.sh"
    else
        echo "Error: Rocky Shield launcher not found" >&2
        exit 1
    fi
fi
