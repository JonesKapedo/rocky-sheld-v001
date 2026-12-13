#!/usr/bin/env bash
# ROCKY SHIELD v5 — Cross-Platform Installer
# Supports: Linux (Termux & native), Windows (Git Bash)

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

echo -e "${CYAN}[1/5] Checking dependencies...${NC}"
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

# Python agent deps (best effort)
if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
  PY=$(command -v python3 || command -v python)
  "$PY" -m pip install --user -q psutil watchdog 2>/dev/null && \
    echo -e "${GREEN}  ✓ Python agent deps (psutil, watchdog)${NC}" || \
    echo -e "${YELLOW}  ⚠ Could not pip-install psutil/watchdog — agent may use limited mode${NC}"
fi

echo -e "${CYAN}[2/5] Setting up directories...${NC}"
mkdir -p "$SHIELD_DIR"/{logs,baseline,quarantine,state,agent}
echo -e "${GREEN}  ✓ $SHIELD_DIR${NC}"

echo -e "${CYAN}[3/5] Installing shield scripts + Python agent...${NC}"
cp "$SCRIPT_DIR/rockyshield.sh" "$SHIELD_DIR/rockyshield.sh"
cp "$SCRIPT_DIR/monitor.sh"     "$SHIELD_DIR/monitor.sh"
chmod +x "$SHIELD_DIR/rockyshield.sh" "$SHIELD_DIR/monitor.sh"
if [ -f "$SCRIPT_DIR/agent/realtime_agent.py" ]; then
  cp "$SCRIPT_DIR/agent/realtime_agent.py" "$SHIELD_DIR/agent/realtime_agent.py"
  chmod +x "$SHIELD_DIR/agent/realtime_agent.py"
  echo -e "${GREEN}  ✓ Native Python realtime agent installed${NC}"
fi
echo -e "${GREEN}  ✓ Scripts installed${NC}"

echo -e "${CYAN}[4/5] Setting up 'shield' command...${NC}"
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

echo -e "${CYAN}[5/5] Initial scan...${NC}"
bash "$SHIELD_DIR/rockyshield.sh" full 2>/dev/null || true

echo ""
echo -e "${GREEN}${BOLD}  ROCKY SHIELD v5 INSTALLED ✓${NC}"
echo -e "  Platform: $OS_TYPE$($IS_TERMUX && echo ' (Termux)')"
echo -e "  Realtime: Python agent (psutil) preferred; bash fallback if needed"
echo ""
echo -e "  ${BOLD}Quick start:${NC}"
echo -e "    shield start        Start realtime agent"
echo -e "    shield autokill on  Enable elimination"
echo -e "    shield              Full malware sweep"
echo -e "    bash run_gui.sh     Open command center"
echo ""
