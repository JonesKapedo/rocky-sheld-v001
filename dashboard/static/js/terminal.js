/* ═══════════════════════════════════════════════════════
   ROCKY SHIELD v4.0 — Terminal WebSocket Handler
   ═══════════════════════════════════════════════════════ */

const socket = io({ transports: ['websocket', 'polling'] });

const output   = document.getElementById('termOutput');
const input    = document.getElementById('termInput');
const runBtn   = document.getElementById('runBtn');
const connEl   = document.getElementById('connStatus');
const monBadge = document.getElementById('monitorBadge');
const monStatus= document.getElementById('monitorStatus');

let busy    = false;
let history = [];
let histIdx = -1;
let runner  = null;

// ── Socket lifecycle ───────────────────────────────────
socket.on('connect', () => {
  if (connEl) { connEl.textContent = '● CONNECTED'; connEl.classList.remove('disconnected'); }
  appendLine('Connection established.', 'term-system');
});

socket.on('disconnect', () => {
  if (connEl) { connEl.textContent = '○ DISCONNECTED'; connEl.classList.add('disconnected'); }
  appendLine('Connection lost — reload to reconnect.', 'term-error');
  setBusy(false);
});

// ── Receive output lines ────────────────────────────────
socket.on('output', ({ text, type }) => {
  removeRunner();

  if (text === '__CLEAR__') { clearScreen(); return; }

  const cssClass = resolveClass(text, type);
  appendLine(text, cssClass);
});

socket.on('cmd_done', () => {
  setBusy(false);
  removeRunner();
});

// ── Classify output lines ───────────────────────────────
function resolveClass(text, type) {
  if (type === 'cmd')    return 'term-cmd';
  if (type === 'error')  return 'term-error';
  if (type === 'system') return 'term-system';
  if (type === 'ok')     return 'term-done-ok';

  // Auto-detect from content
  const t = text.toUpperCase();
  if (t.includes('[ALERT]'))   return 'term-alert';
  if (t.includes('[WARN]'))    return 'term-warn';
  if (t.includes('[OK]'))      return 'term-ok';
  if (t.includes('[INFO]'))    return 'term-info';
  if (t.includes('[ERROR]'))   return 'term-error';
  if (t.includes('KILLED') || t.includes('QUARANTINED')) return 'term-warn';
  if (t.includes('── DONE') && type === 'ok')  return 'term-done-ok';
  if (t.includes('── DONE') && type === 'error') return 'term-done-err';
  if (t.startsWith('$ '))      return 'term-cmd';
  if (t.includes('══════') || t.includes('──────') || t.includes('━━━━')) return 'term-muted';

  return 'term-out';
}

// ── DOM helpers ─────────────────────────────────────────
function appendLine(text, cssClass) {
  if (!output) return;
  const div = document.createElement('div');
  div.className = `term-line ${cssClass}`;
  div.textContent = text;
  output.appendChild(div);
  output.scrollTop = output.scrollHeight;
  return div;
}

function removeRunner() {
  if (runner && runner.parentNode) {
    runner.parentNode.removeChild(runner);
    runner = null;
  }
}

function showRunner() {
  removeRunner();
  const div = document.createElement('div');
  div.className = 'running-indicator';
  div.innerHTML = '<span class="spin"></span> running…';
  output.appendChild(div);
  output.scrollTop = output.scrollHeight;
  runner = div;
}

function clearScreen() {
  if (output) {
    output.innerHTML = '';
    appendLine('Screen cleared.', 'term-muted');
  }
}

// ── Busy state ─────────────────────────────────────────
function setBusy(val) {
  busy = val;
  if (input)  input.disabled = val;
  if (runBtn) runBtn.disabled = val;
  if (!val && input) input.focus();
}

// ── Command execution ──────────────────────────────────
function submitCommand(cmdOverride) {
  if (busy) return;
  const cmd = (cmdOverride || input.value.trim());
  if (!cmd) return;

  // Save to history
  if (!cmdOverride) {
    history.unshift(cmd);
    if (history.length > 50) history.pop();
    histIdx = -1;
    input.value = '';
  }

  setBusy(true);
  showRunner();

  // Handle clear locally
  if (cmd.toLowerCase() === 'clear' || cmd.toLowerCase() === 'cls') {
    removeRunner();
    clearScreen();
    setBusy(false);
    return;
  }

  socket.emit('run_command', { command: cmd });
}

// Expose for HTML onclick
function runCmd(cmd) {
  submitCommand(cmd);
}

function authorizeFromInput() {
  const toolInput = document.getElementById('authToolInput');
  const name = toolInput ? toolInput.value.trim() : '';
  if (!name) return;
  submitCommand(`shield authorize ${name}`);
  if (toolInput) toolInput.value = '';
}

// ── Keyboard ───────────────────────────────────────────
if (input) {
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') {
      submitCommand();
      return;
    }
    // History navigation
    if (e.key === 'ArrowUp') {
      e.preventDefault();
      if (histIdx < history.length - 1) {
        histIdx++;
        input.value = history[histIdx];
        // Move cursor to end
        setTimeout(() => { input.selectionStart = input.selectionEnd = input.value.length; }, 0);
      }
    }
    if (e.key === 'ArrowDown') {
      e.preventDefault();
      if (histIdx > 0) {
        histIdx--;
        input.value = history[histIdx];
      } else {
        histIdx = -1;
        input.value = '';
      }
    }
    // Tab completion — basic hints
    if (e.key === 'Tab') {
      e.preventDefault();
      const val = input.value.trim();
      const subcommands = [
        'shield', 'shield full', 'shield quick', 'shield pkg', 'shield net',
        'shield proc', 'shield persist', 'shield integrity', 'shield perms',
        'shield scripts', 'shield files', 'shield start', 'shield stop',
        'shield restart', 'shield status', 'shield logs', 'shield quarantine',
        'shield autokill on', 'shield autokill off', 'shield authorize', 'shield revoke',
        'shield help', 'clear',
      ];
      const match = subcommands.find(c => c.startsWith(val) && c !== val);
      if (match) input.value = match;
    }
  });

  // Autofocus
  input.focus();
}

// ── Update monitor status after commands ──────────────────
socket.on('output', ({ text, type }) => {
  // Update monitor badge based on output
  if (text.includes('Monitor started') || text.includes('RUNNING')) {
    if (monBadge) {
      monBadge.className = 'nav-status status-on';
      monBadge.innerHTML = '<span class="status-dot"></span> Monitor ON';
    }
    if (monStatus) {
      monStatus.textContent = 'RUNNING';
      monStatus.className = 's-val s-green';
    }
    if (document.getElementById('monitorSwitch')) {
      document.getElementById('monitorSwitch').classList.add('active');
    }
  }
  if (text.includes('Monitor stopped') || text.includes('STOPPED')) {
    if (monBadge) {
      monBadge.className = 'nav-status status-off';
      monBadge.innerHTML = '<span class="status-dot"></span> Monitor OFF';
    }
    if (monStatus) {
      monStatus.textContent = 'STOPPED';
      monStatus.className = 's-val s-red';
    }
    if (document.getElementById('monitorSwitch')) {
      document.getElementById('monitorSwitch').classList.remove('active');
    }
  }
  if (text.includes('AUTO-KILL ENABLED')) {
    if (document.getElementById('autokillSwitch')) {
      document.getElementById('autokillSwitch').classList.add('active');
    }
    if (document.getElementById('autokillStatus')) {
      document.getElementById('autokillStatus').textContent = 'ARMED';
      document.getElementById('autokillStatus').className = 's-val s-red';
    }
  }
  if (text.includes('AUTO-KILL DISABLED')) {
    if (document.getElementById('autokillSwitch')) {
      document.getElementById('autokillSwitch').classList.remove('active');
    }
    if (document.getElementById('autokillStatus')) {
      document.getElementById('autokillStatus').textContent = 'OFF';
      document.getElementById('autokillStatus').className = 's-val s-muted';
    }
  }
});
