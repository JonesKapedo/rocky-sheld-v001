/* ═══════════════════════════════════════════════════════
   ROCKY SHIELD v4.0 — Action runner + scan strip + summaries
   ═══════════════════════════════════════════════════════ */

const socket = io({ transports: ['websocket', 'polling'] });

function getOutputEl() {
  return document.getElementById('actionOutput') || document.getElementById('actionOutputDash');
}
function getConnEl() {
  return document.getElementById('connStatus') || document.getElementById('connStatusInline');
}
let connEl   = getConnEl();
const monStatus= document.getElementById('monitorStatus');

let busy = false;
let runnerEl = null;
let scanSession = null;
let _lastCommandLabel = '';

function stripStripMeta() {
  return {
    strip: document.getElementById('rsScanStrip'),
    dot: document.getElementById('rsScanStripDot'),
    label: document.getElementById('rsScanStripLabel'),
    msg: document.getElementById('rsScanStripMsg'),
    summary: document.getElementById('rsScanStripSummary'),
    reco: document.getElementById('rsScanStripReco'),
    toggle: document.getElementById('rsScanStripToggle'),
    body: document.getElementById('rsScanStripBody'),
  };
}

function isScanCommand(cmd) {
  const c = String(cmd || '').toLowerCase();
  if (!c.startsWith('shield')) return false;
  const sub = c.replace(/^shield\s*/i, '').trim().split(/\s+/)[0] || '';
  return ['full', 'scan', 'quick', 'pkg', 'packages', 'net', 'network', 'proc', 'processes', 'persist', 'integrity', 'perms', 'scripts', 'files', 'logs', 'status', 'help'].includes(sub);
}

function beginScanSession(label) {
  scanSession = {
    label: label || 'Operation',
    lines: [],
    alerts: 0,
    warns: 0,
    oks: 0,
    errors: 0,
  };
  _lastCommandLabel = label || '';
  try { if (typeof window.rsSetTelemetryPulse === 'function') window.rsSetTelemetryPulse(true); } catch(e){}
  const m = stripStripMeta();
  if (!m.strip) return;
  m.strip.classList.add('expanded');
  m.strip.classList.remove('done');
  if (m.toggle) { m.toggle.textContent = 'Hide details'; m.toggle.setAttribute('aria-expanded', 'true'); }
  if (m.dot) { m.dot.className = 'rs-scan-dot running'; }
  if (m.label) m.label.textContent = 'Running: ' + (label || 'command');
  if (m.msg) m.msg.textContent = 'Please wait — output streams in the operations log and details appear here.';
  if (m.summary) m.summary.textContent = '';
  if (m.reco) m.reco.innerHTML = '';
  try { if (typeof window.rsTermModalSetScanState === 'function') window.rsTermModalSetScanState('run', 'Running: ' + (label || 'command')); } catch(e){}
}

function buildRecommendations(sess, exitCode) {
  const items = [];
  const lab = (sess && sess.label) || 'this task';
  const l = lab.toLowerCase();

  if (exitCode !== 0) {
    items.push('The command exited with errors. Review the full output above for stack traces or missing permissions (try running Rocky Shield with elevated privileges if system paths were involved).');
  }
  if (sess && sess.alerts > 0) {
    items.push(`Found ${sess.alerts} alert(s). Open <strong>Logs</strong> for details, inspect <strong>Processes</strong> for suspicious entries, and use <strong>Quarantine</strong> / <strong>Rules</strong> to contain threats. Consider running a <strong>Full scan</strong> again after changes.`);
  }
  if (sess && sess.warns > 0 && (!sess.alerts || sess.alerts === 0)) {
    items.push(`Found ${sess.warns} warning(s). Review them carefully; some may be expected on your system (dev tools, custom paths). Document anything unusual.`);
  }
  if (l.includes('quick') || l.includes('proc') || l.includes('network') || l.includes('net')) {
    items.push('For deeper assurance, run a <strong>Full scan</strong> when convenient and ensure <strong>Monitor</strong> is on if you want continuous background checks.');
  }
  if (l.includes('full') || l.includes('scan') && !l.includes('quick')) {
    if (sess && sess.alerts === 0 && sess.warns === 0 && exitCode === 0) {
      items.push('No alerts or warnings were detected in this run. Keep <strong>Monitor</strong> active and re-run periodically, especially after installing new software.');
    }
  }
  if (l.includes('start') && exitCode === 0) {
    items.push('Monitor is running. Check <strong>Status</strong> and <strong>Logs</strong> periodically; enable <strong>Auto-kill</strong> only if you understand the policy and have reviewed alerts.');
  }
  if (l.includes('stop') && exitCode === 0) {
    items.push('Monitor stopped. Run <strong>Start monitor</strong> again for ongoing protection, or use manual scans before sensitive work.');
  }
  if (items.length === 0) {
    if (exitCode === 0) {
      items.push('Task completed successfully. If this was a scan, review any highlighted lines above; no alerts/warnings were counted in the summary text.');
    } else {
      items.push('Task finished with a non-zero exit code. Check the operations log for details and retry after resolving the reported issue.');
    }
  }
  return items;
}

function finishScanSession(exitCode, doneText) {
  try { if (typeof window.rsSetTelemetryPulse === 'function') window.rsSetTelemetryPulse(false); } catch(e){}
  const m = stripStripMeta();
  if (!m.strip || !scanSession) {
    if (m && m.strip) {
      if (m.dot) m.dot.className = exitCode === 0 ? 'rs-scan-dot done-ok' : 'rs-scan-dot done-err';
      if (m.label) m.label.textContent = exitCode === 0 ? 'Last run finished' : 'Last run finished with errors';
      if (m.msg) m.msg.textContent = doneText || ('Exit code ' + exitCode);
      if (m.summary && doneText) m.summary.textContent = doneText;
    }
    try { if (typeof window.rsTermModalSetScanState === 'function') window.rsTermModalSetScanState('done', exitCode === 0 ? 'Complete' : 'Finished with errors', exitCode); } catch(e){}
    return;
  }
  const sess = scanSession;
  scanSession = null;
  const ok = exitCode === 0 && sess.errors === 0;
  if (m.dot) m.dot.className = ok ? 'rs-scan-dot done-ok' : 'rs-scan-dot done-err';
  if (m.label) m.label.textContent = ok ? 'Completed: ' + sess.label : 'Finished (attention needed): ' + sess.label;
  if (m.msg) m.msg.textContent = (doneText || '').replace(/^──\s*/,'').replace(/\s*──$/,'') || ('Finished with exit code ' + exitCode);

  const summaryLines = [
    'Operation: ' + sess.label,
    'Exit code: ' + exitCode,
    'Alerts (from output): ' + sess.alerts,
    'Warnings (from output): ' + sess.warns,
    'Passed/OK markers (from output): ' + sess.oks,
    'Error markers (from output): ' + sess.errors,
    '',
    'Recent output (last lines):',
    ...sess.lines.slice(-40),
  ];
  if (m.summary) m.summary.textContent = summaryLines.join('\n');

  const recos = buildRecommendations(sess, exitCode);
  if (m.reco) {
    m.reco.innerHTML = '<h4>Recommendations &amp; follow-up actions</h4><ul>' + recos.map(function(r){ return '<li>' + r + '</li>'; }).join('') + '</ul>';
  }
  try { if (typeof window.rsTermModalSetScanState === 'function') window.rsTermModalSetScanState('done', ok ? 'Completed: ' + sess.label : 'Needs attention: ' + sess.label, exitCode); } catch(e){}
}

socket.on('connect', () => {
  connEl = getConnEl();
  if (connEl) { connEl.textContent = '◉ CONNECTED'; connEl.classList.remove('disconnected'); }
  appendLine('Connection established.', 'term-system');
});

socket.on('disconnect', () => {
  connEl = getConnEl();
  if (connEl) { connEl.textContent = '○ DISCONNECTED'; connEl.classList.add('disconnected'); }
  appendLine('Connection lost — reload to reconnect.', 'term-error');
  setBusy(false);
});

socket.on('output', ({ text, type }) => {
  removeRunner();
  if (text === '__CLEAR__') { clearScreen(); return; }
  const cssClass = resolveClass(text, type);
  appendLine(text, cssClass);

  if (scanSession) {
    scanSession.lines.push(text);
    const t = String(text).toUpperCase();
    if (t.includes('[ALERT]')) scanSession.alerts++;
    if (t.includes('[WARN]')) scanSession.warns++;
    if (t.includes('[OK]')) scanSession.oks++;
    if (t.includes('[ERROR]') || cssClass === 'term-error') scanSession.errors++;
  }
});

socket.on('cmd_done', () => {
  setBusy(false);
  removeRunner();
});

function resolveClass(text, type) {
  if (type === 'cmd')    return 'term-cmd';
  if (type === 'error')  return 'term-error';
  if (type === 'system') return 'term-system';
  if (type === 'ok')     return 'term-done-ok';
  const t = String(text || '').toUpperCase();
  if (t.includes('[ALERT]'))   return 'term-alert';
  if (t.includes('[WARN]'))    return 'term-warn';
  if (t.includes('[OK]'))      return 'term-ok';
  if (t.includes('[INFO]'))    return 'term-info';
  if (t.includes('[ERROR]'))   return 'term-error';
  if (t.includes('KILLED') || t.includes('QUARANTINED')) return 'term-warn';
  if (t.includes('── DONE'))  return type === 'error' ? 'term-done-err' : 'term-done-ok';
  if (t.startsWith('$ '))      return 'term-cmd';
  if (t.includes('══════') || t.includes('──────') || t.includes('━━━━')) return 'term-muted';
  return 'term-out';
}

function appendLine(text, cssClass) {
  const outEl = getOutputEl();
  if (!outEl) return null;
  const div = document.createElement('div');
  div.className = 'term-line ' + cssClass;
  div.textContent = text;
  outEl.appendChild(div);
  outEl.scrollTop = outEl.scrollHeight;
  const doneMatch = String(text || '').match(/──\s*done\s*\(exit\s*(\d+)\)\s*──/i);
  if (doneMatch) {
    const code = parseInt(doneMatch[1], 10);
    finishScanSession(isNaN(code) ? 1 : code, text);
    try {
      var dock = document.getElementById('rsTermDockBtn');
      var modal = document.getElementById('rsTermModal');
      var minimized = modal && !modal.classList.contains('rs-term-modal-open');
      if (dock && (minimized || (window.__rsTermBusy === false && dock.style.display !== 'none'))) {
        if (typeof window.rsTermModalNotifyDone === 'function') window.rsTermModalNotifyDone();
      } else if (minimized) {
        if (typeof window.rsTermModalNotifyDone === 'function') window.rsTermModalNotifyDone();
      } else if (document.hidden && typeof window.rsTermModalNotifyDone === 'function') {
        window.rsTermModalNotifyDone();
      }
    } catch(e){}
  }
  return div;
}

function removeRunner() {
  if (runnerEl && runnerEl.parentNode) {
    runnerEl.parentNode.removeChild(runnerEl);
    runnerEl = null;
  }
}

function showRunner() {
  removeRunner();
  const outEl = getOutputEl();
  if (!outEl) return;
  const div = document.createElement('div');
  div.className = 'running-indicator term-muted';
  div.textContent = 'Running…';
  outEl.appendChild(div);
  outEl.scrollTop = outEl.scrollHeight;
  runnerEl = div;
}

function clearScreen() {
  const outEl = getOutputEl();
  if (outEl) {
    outEl.innerHTML = '';
    appendLine('Output cleared.', 'term-muted');
  }
}

function setBusy(val) {
  busy = val;
  if (typeof window.rsTermModalSyncBusy === 'function') window.rsTermModalSyncBusy(val);
  document.querySelectorAll('[data-action-btn]').forEach(function(b){ b.disabled = val; });
  var rb = document.getElementById('clearOutputBtn');
  if (rb) rb.disabled = false;
}

function submitCommand(cmdOverride) {
  if (busy) return;
  const cmd = String(cmdOverride || '').trim();
  if (!cmd) return;
  setBusy(true);
  showRunner();
  if (cmd.toLowerCase() === 'clear' || cmd.toLowerCase() === 'cls') {
    removeRunner();
    clearScreen();
    setBusy(false);
    scanSession = null;
    return;
  }
  if (isScanCommand(cmd)) beginScanSession(cmd);
  else {
    const m = stripStripMeta();
    if (m.strip) {
      if (m.dot) m.dot.className = 'rs-scan-dot running';
      if (m.label) m.label.textContent = 'Running: ' + cmd;
      if (m.msg) m.msg.textContent = 'Command in progress…';
    }
    scanSession = null;
  }
  socket.emit('run_command', { command: cmd });
}

function runCmd(cmd) {
  submitCommand(cmd);
}

function authorizeFromInput() {
  const toolInput = document.getElementById('authToolInput');
  const name = toolInput ? toolInput.value.trim() : '';
  if (!name) return;
  submitCommand('shield authorize ' + name);
}

socket.on('output', ({ text }) => {
  const t = String(text || '');
  if (t.includes('Monitor started')) {
    if (monStatus) { monStatus.textContent = 'RUNNING'; monStatus.className = 's-val s-green'; }
    const ms = document.getElementById('monitorSwitch'); if (ms) ms.classList.add('active');
    const td = document.getElementById('topMonDot'); if (td) { td.classList.remove('off'); td.classList.add('on'); }
    const tv = document.getElementById('topMonVal'); if (tv) tv.textContent = 'ON';
    const sb = document.getElementById('rsShieldPowerBtn'); if (sb) { sb.classList.add('rs-power-on'); sb.classList.remove('rs-power-off'); }
    const mm = document.getElementById('rsMenuMonText'); if (mm) { mm.textContent = 'Running'; mm.classList.add('is-on'); mm.classList.remove('is-off'); }
  }
  if (t.includes('Monitor stopped')) {
    if (monStatus) { monStatus.textContent = 'STOPPED'; monStatus.className = 's-val s-red'; }
    const ms = document.getElementById('monitorSwitch'); if (ms) ms.classList.remove('active');
    const td = document.getElementById('topMonDot'); if (td) { td.classList.remove('on'); td.classList.add('off'); }
    const tv = document.getElementById('topMonVal'); if (tv) tv.textContent = 'OFF';
    const sb = document.getElementById('rsShieldPowerBtn'); if (sb) { sb.classList.remove('rs-power-on'); sb.classList.add('rs-power-off'); }
    const mm = document.getElementById('rsMenuMonText'); if (mm) { mm.textContent = 'Stopped'; mm.classList.remove('is-on'); mm.classList.add('is-off'); }
  }
  if (t.includes('AUTO-KILL ENABLED')) {
    const as = document.getElementById('autokillStatus'); if (as) { as.textContent = 'ARMED'; as.className = 's-val s-red'; }
    const ak = document.getElementById('autokillSwitch'); if (ak) ak.classList.add('active');
    const ad = document.getElementById('topAkDot'); if (ad) { ad.classList.remove('off'); ad.classList.add('on'); }
    const av = document.getElementById('topAkVal'); if (av) av.textContent = 'ARMED';
    const am = document.getElementById('rsMenuAkText'); if (am) { am.textContent = 'Armed'; am.classList.add('is-on'); am.classList.remove('is-off'); }
    const al = document.getElementById('rsMenuAkActionLabel'); if (al) al.textContent = 'Disable auto-kill';
  }
  if (t.includes('AUTO-KILL DISABLED')) {
    const as = document.getElementById('autokillStatus'); if (as) { as.textContent = 'OFF'; as.className = 's-val s-muted'; }
    const ak = document.getElementById('autokillSwitch'); if (ak) ak.classList.remove('active');
    const ad = document.getElementById('topAkDot'); if (ad) { ad.classList.remove('on'); ad.classList.add('off'); }
    const av = document.getElementById('topAkVal'); if (av) av.textContent = 'OFF';
    const am = document.getElementById('rsMenuAkText'); if (am) { am.textContent = 'Off'; am.classList.remove('is-on'); am.classList.add('is-off'); }
    const al = document.getElementById('rsMenuAkActionLabel'); if (al) al.textContent = 'Enable auto-kill';
  }
});

(function initStrip(){
  const m = stripStripMeta();
  if (!m.toggle || !m.strip) return;
  m.toggle.addEventListener('click', function(){
    const expanded = m.strip.classList.toggle('expanded');
    m.toggle.textContent = expanded ? 'Hide details' : 'Show details';
    m.toggle.setAttribute('aria-expanded', expanded ? 'true' : 'false');
  });
})();

(function(){
  var outEl = getOutputEl();
  if (outEl && outEl.querySelectorAll('.term-line').length === 0) {
    appendLine('Rocky Shield operations console ready. Use the action buttons to run scans and controls.', 'term-system');
  }
})();