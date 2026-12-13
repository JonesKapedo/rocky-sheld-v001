#!/usr/bin/env bash
# ROCKY SHIELD v5 — Cross-Platform Installer
# Supports: Linux (Termux & native), Windows (Git Bash)
# Uses a dedicated venv for Python agent deps (avoids PEP 668 externally-managed-environment).

set -e

OS_TYPE="linux"
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) OS_TYPE="windows" ;;
  Darwin*)               OS_TYPE="macos"   ;;
esac
IS_TERMUX=false
[ -d "/data/data/com.termux" ] && IS_TERMUX=true

SHIELD_DIR="$HOME/.rocky-shield"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VENV_DIR="$SHIELD_DIR/venv"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

echo -e "${BOLD}"
echo "  ██████╗  ██████╗  ██████╗██╗  ██╗██╗   ██╗"
echo "  ██╔══██╗██╔═══██╗██╔════╝██║ ██╔╝╚██╗ ██╔╝"
echo "  ██████╔╝██║   ██║██║     █████╔╝  ╚████╔╝ "
echo "  ██╔══██╗██║   ██║██║     ██╔═██╗   ╚██╔╝  "
echo "  ██║  ██║╚██████╔╝╚██████╗██║  ██╗   ██║   "
echo "  ╚═╝  ╚═╝ ╚═════╝  ╚═════╝╚═╝  ╚═╝   ╚═╝   "
echo -e "  ${CYAN}SHIELD v5 — Installer (Platform: $OS_TYPE)${NC}${NC}"
echo ""

echo -e "${CYAN}[1/6] Checking dependencies...${NC}"
if $IS_TERMUX; then
  pkg install -y coreutils procps iproute2 openssl-tool python 2>/dev/null || true
  echo -e "${GREEN}  ✓ Termux packages installed${NC}"
elif [ "$OS_TYPE" = "windows" ]; then
  for cmd in bash grep awk sed find; do
    command -v "$cmd" &>/dev/null || { echo -e "${RED}  ✗ Missing $cmd — install Git Bash${NC}"; exit 1; }
  done
  echo -e "${GREEN}  ✓ Git Bash environment OK${NC}"
else
  for cmd in ps ss; do
    command -v "$cmd" &>/dev/null || echo -e "${YELLOW}  ⚠ $cmd not found${NC}"
  done
  echo -e "${GREEN}  ✓ Linux environment OK${NC}"
fi

PY_SYS=""
if command -v python3 >/dev/null 2>&1; then PY_SYS=$(command -v python3)
elif command -v python >/dev/null 2>&1; then PY_SYS=$(command -v python)
fi

echo -e "${CYAN}[2/6] Setting up directories...${NC}"
mkdir -p "$SHIELD_DIR"/{logs,baseline,quarantine,state,agent}
echo -e "${GREEN}  ✓ $SHIELD_DIR${NC}"

echo -e "${CYAN}[3/6] Python venv for agent (PEP 668 safe)...${NC}"
if [ -n "$PY_SYS" ]; then
  if [ ! -x "$VENV_DIR/bin/python" ] && [ ! -x "$VENV_DIR/Scripts/python.exe" ]; then
    "$PY_SYS" -m venv "$VENV_DIR" 2>/dev/null || {
      echo -e "${YELLOW}  ⚠ python -m venv failed — trying ensurepip / venv package${NC}"
      "$PY_SYS" -m ensurepip --upgrade 2>/dev/null || true
      "$PY_SYS" -m venv "$VENV_DIR" 2>/dev/null || true
    }
  fi

  VENV_PY=""
  if [ -x "$VENV_DIR/bin/python" ]; then VENV_PY="$VENV_DIR/bin/python"
  elif [ -x "$VENV_DIR/Scripts/python.exe" ]; then VENV_PY="$VENV_DIR/Scripts/python.exe"
  fi

  if [ -n "$VENV_PY" ]; then
    "$VENV_PY" -m pip install --upgrade pip -q 2>/dev/null || true
    if [ -f "$SCRIPT_DIR/requirements-agent.txt" ]; then
      "$VENV_PY" -m pip install -q -r "$SCRIPT_DIR/requirements-agent.txt" && \
        echo -e "${GREEN}  ✓ Agent deps installed into $VENV_DIR${NC}" || \
        echo -e "${YELLOW}  ⚠ pip install in venv failed${NC}"
    else
      "$VENV_PY" -m pip install -q psutil watchdog && \
        echo -e "${GREEN}  ✓ psutil + watchdog in venv${NC}" || \
        echo -e "${YELLOW}  ⚠ pip install in venv failed${NC}"
    fi
    # Also install dashboard deps into repo venv if present
    if [ -d "$SCRIPT_DIR/venv" ] || [ -f "$SCRIPT_DIR/pyproject.toml" ]; then
      if [ ! -x "$SCRIPT_DIR/venv/bin/python" ]; then
        "$PY_SYS" -m venv "$SCRIPT_DIR/venv" 2>/dev/null || true
      fi
      if [ -x "$SCRIPT_DIR/venv/bin/python" ]; then
        "$SCRIPT_DIR/venv/bin/python" -m pip install -q -r "$SCRIPT_DIR/requirements-agent.txt" 2>/dev/null || true
        "$SCRIPT_DIR/venv/bin/python" -m pip install -q flask flask-socketio psutil eventlet 2>/dev/null || true
      fi
    fi
  else
    echo -e "${YELLOW}  ⚠ Could not create venv at $VENV_DIR${NC}"
    echo -e "${YELLOW}    On Debian/Ubuntu: sudo apt install python3-venv python3-pip${NC}"
    echo -e "${YELLOW}    Then re-run: bash install.sh${NC}"
  fi
else
  echo -e "${YELLOW}  ⚠ No python3 found — bash monitor fallback only${NC}"
fi

echo -e "${CYAN}[4/6] Installing shield scripts + Python agent...${NC}"
cp "$SCRIPT_DIR/rockyshield.sh" "$SHIELD_DIR/rockyshield.sh"
cp "$SCRIPT_DIR/monitor.sh"     "$SHIELD_DIR/monitor.sh"
chmod +x "$SHIELD_DIR/rockyshield.sh" "$SHIELD_DIR/monitor.sh"
if [ -f "$SCRIPT_DIR/agent/realtime_agent.py" ]; then
  cp "$SCRIPT_DIR/agent/realtime_agent.py" "$SHIELD_DIR/agent/realtime_agent.py"
  chmod +x "$SHIELD_DIR/agent/realtime_agent.py"
  echo -e "${GREEN}  ✓ Native Python realtime agent installed${NC}"
fi
if [ -f "$SCRIPT_DIR/requirements-agent.txt" ]; then
  cp "$SCRIPT_DIR/requirements-agent.txt" "$SHIELD_DIR/requirements-agent.txt"
fi
echo -e "${GREEN}  ✓ Scripts installed${NC}"

echo -e "${CYAN}[5/6] Setting up 'shield' command...${NC}"
if [ "$OS_TYPE" = "windows" ]; then
  BASH_PROFILE="$HOME/.bash_profile"
  if ! grep -q 'alias shield=' "$BASH_PROFILE" 2>/dev/null; then
    echo '' >> "$BASH_PROFILE"
    echo '# Rocky Shield' >> "$BASH_PROFILE"
    echo 'alias shield="$HOME/.rocky-shield/rockyshield.sh"' >> "$BASH_PROFILE"
  fi
  echo -e "${GREEN}  ✓ Alias in $BASH_PROFILE${NC}"
else
  BASH_RC="$HOME/.bashrc"
  grep -q 'alias shield=' "$BASH_RC" 2>/dev/null || {
    echo '' >> "$BASH_RC"
    echo '# Rocky Shield' >> "$BASH_RC"
    echo 'alias shield="$HOME/.rocky-shield/rockyshield.sh"' >> "$BASH_RC"
  }
  echo -e "${GREEN}  ✓ Alias in $BASH_RC${NC}"
fi

echo -e "${CYAN}[6/6] Initial scan...${NC}"
bash "$SHIELD_DIR/rockyshield.sh" full 2>/dev/null || true

echo ""
echo -e "${GREEN}${BOLD}  ROCKY SHIELD v5 INSTALLED ✓${NC}"
echo -e "  Platform: $OS_TYPE$($IS_TERMUX && echo ' (Termux)')"
echo -e "  Python agent venv: $VENV_DIR"
echo -e "  (Does not touch system Python — PEP 668 safe)"
echo ""
echo -e "  ${BOLD}Quick start:${NC}"
echo -e "    shield start        Start realtime agent"
echo -e "    shield autokill on  Enable elimination"
echo -e "    shield              Full malware sweep"
echo -e "    bash run_gui.sh     Open command center"
echo ""
