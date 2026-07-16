#!/usr/bin/env bash
# ROCKY SHIELD v3.0 — Cross-Platform Installer
# Supports: Linux (Termux & native), Windows (Git Bash)

set -e

# ═══════════════════════════════════════════
# OS DETECTION
# ═══════════════════════════════════════════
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
echo -e "  ${CYAN}SHIELD v3.0 — Installer (Platform: $OS_TYPE)${NC}${NC}"
echo ""

# ═══════════════════════════════════════════
# [1/4] DEPENDENCIES
# ═══════════════════════════════════════════
echo -e "${CYAN}[1/4] Checking dependencies...${NC}"

if $IS_TERMUX; then
  pkg install -y coreutils procps iproute2 openssl-tool 2>/dev/null
  echo -e "${GREEN}  ✓ Termux packages installed${NC}"

elif [ "$OS_TYPE" = "windows" ]; then
  missing=()
  for cmd in bash grep awk sed find; do
    command -v "$cmd" &>/dev/null || missing+=("$cmd")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    echo -e "${RED}  ✗ Missing tools: ${missing[*]}${NC}"
    echo -e "${YELLOW}  Rocky Shield requires Git Bash (https://git-scm.com).${NC}"
    echo -e "${YELLOW}  Install Git for Windows and re-run this script in Git Bash.${NC}"
    exit 1
  fi
  # Check for winget (Windows Package Manager) — optional
  if command -v winget &>/dev/null; then
    echo -e "${GREEN}  ✓ winget detected (package audit enabled)${NC}"
  else
    echo -e "${YELLOW}  ⚠ winget not found — package audit will use wmic (limited)${NC}"
  fi
  echo -e "${GREEN}  ✓ Git Bash environment OK${NC}"

elif [ "$OS_TYPE" = "macos" ]; then
  if command -v brew &>/dev/null; then
    brew install coreutils 2>/dev/null || true
    echo -e "${GREEN}  ✓ macOS dependencies ready${NC}"
  else
    echo -e "${YELLOW}  ⚠ Homebrew not found. Some features may be limited.${NC}"
  fi

else
  # Native Linux
  for cmd in ps ss sha256sum; do
    command -v "$cmd" &>/dev/null || echo -e "${YELLOW}  ⚠ $cmd not found (some scans limited)${NC}"
  done
  echo -e "${GREEN}  ✓ Linux environment OK${NC}"
fi

# ═══════════════════════════════════════════
# [2/4] DIRECTORIES
# ═══════════════════════════════════════════
echo -e "${CYAN}[2/4] Setting up directories...${NC}"
mkdir -p "$SHIELD_DIR"/{logs,baseline,quarantine}
echo -e "${GREEN}  ✓ $SHIELD_DIR${NC}"

# ═══════════════════════════════════════════
# [3/4] INSTALL SCRIPTS
# ═══════════════════════════════════════════
echo -e "${CYAN}[3/4] Installing shield scripts...${NC}"
cp "$SCRIPT_DIR/rockyshield.sh" "$SHIELD_DIR/rockyshield.sh"
cp "$SCRIPT_DIR/monitor.sh"     "$SHIELD_DIR/monitor.sh"
chmod +x "$SHIELD_DIR/rockyshield.sh" "$SHIELD_DIR/monitor.sh"
echo -e "${GREEN}  ✓ Scripts installed${NC}"

# ═══════════════════════════════════════════
# [4/4] COMMAND SETUP
# ═══════════════════════════════════════════
echo -e "${CYAN}[4/4] Setting up 'shield' command...${NC}"

if [ "$OS_TYPE" = "windows" ]; then
  # Copy the checked-in Windows launchers (they include robust Git Bash path discovery)
  # shield.bat — CMD/PowerShell launcher with explicit Git-for-Windows path fallback
  if [ -f "$SCRIPT_DIR/shield.bat" ]; then
    echo -e "${GREEN}  ✓ shield.bat already present at $SCRIPT_DIR/shield.bat${NC}"
  else
    echo -e "${YELLOW}  ⚠ shield.bat not found — clone the full repo to get it${NC}"
  fi
  # shield.ps1 — PowerShell function wrapper with Git Bash path discovery
  if [ -f "$SCRIPT_DIR/shield.ps1" ]; then
    echo -e "${GREEN}  ✓ shield.ps1 already present at $SCRIPT_DIR/shield.ps1${NC}"
  else
    echo -e "${YELLOW}  ⚠ shield.ps1 not found — clone the full repo to get it${NC}"
  fi

  # Add alias to Git Bash profile
  BASH_PROFILE="$HOME/.bash_profile"
  if ! grep -q 'alias shield=' "$BASH_PROFILE" 2>/dev/null; then
    echo '' >> "$BASH_PROFILE"
    echo '# Rocky Shield' >> "$BASH_PROFILE"
    echo 'alias shield="$HOME/.rocky-shield/rockyshield.sh"' >> "$BASH_PROFILE"
    echo -e "${GREEN}  ✓ Alias added to $BASH_PROFILE${NC}"
  else
    echo -e "${GREEN}  ✓ Alias already in $BASH_PROFILE${NC}"
  fi

  echo ""
  echo -e "${YELLOW}  To use 'shield' from cmd/PowerShell:${NC}"
  echo -e "    1. Add ${SCRIPT_DIR} to your system PATH, or"
  echo -e "    2. Dot-source shield.ps1 in your PowerShell profile, or"
  echo -e "    3. Run from Git Bash (alias already added)"

else
  # Linux / Termux / macOS — add alias to .bashrc
  BASH_RC="$HOME/.bashrc"
  grep -q 'alias shield=' "$BASH_RC" 2>/dev/null || {
    echo '' >> "$BASH_RC"
    echo '# Rocky Shield' >> "$BASH_RC"
    echo 'alias shield="$HOME/.rocky-shield/rockyshield.sh"' >> "$BASH_RC"
  }
  echo -e "${GREEN}  ✓ Alias added to $BASH_RC${NC}"
fi

# ═══════════════════════════════════════════
# INITIAL SCAN
# ═══════════════════════════════════════════
echo ""
echo -e "${CYAN}Running initial scan...${NC}"
bash "$SHIELD_DIR/rockyshield.sh" full 2>/dev/null || true
echo ""

echo -e "${GREEN}${BOLD}══════════════════════════════════════${NC}"
echo -e "${GREEN}${BOLD}  ROCKY SHIELD v3.0 INSTALLED ✓${NC}"
echo -e "${GREEN}${BOLD}  Platform: $OS_TYPE$($IS_TERMUX && echo ' (Termux)')${NC}"
echo -e "${GREEN}${BOLD}══════════════════════════════════════${NC}"
echo ""
echo -e "  ${BOLD}Quick start:${NC}"
echo -e "    shield              Full scan"
echo -e "    shield quick        Quick scan"
echo -e "    shield start        Start monitor"
echo -e "    shield status       Check status"
echo -e "    shield logs         View alerts"
echo -e "    shield authorize    Whitelist tools"
echo -e "    shield help         All commands"
echo ""

if [ "$OS_TYPE" = "windows" ]; then
  echo -e "  ${YELLOW}⚠ Restart Git Bash (or run: source ~/.bash_profile) to use 'shield'${NC}"
  echo -e "  ${YELLOW}  From cmd/PowerShell: use shield.bat or shield.ps1${NC}"
else
  echo -e "  ${YELLOW}⚠ Close and reopen terminal (or run: source ~/.bashrc) to use 'shield'${NC}"
fi
echo ""
