(function () {
  var steps = [
    { p: 8,  t: 'Initializing subsystems…', m: 'KERNEL: OK' },
    { p: 22, t: 'Loading shield core modules…', m: 'CORE: LOADED' },
    { p: 38, t: 'Mounting local policy engine…', m: 'POLICY: ARMED' },
    { p: 55, t: 'Waking telemetry bus (offline)…', m: 'BUS: LOCAL' },
    { p: 72, t: 'Preparing command terminal…', m: 'TERM: READY' },
    { p: 88, t: 'Applying metallic UI profile…', m: 'UI: v4.0' },
    { p: 100, t: 'Ready — operator access granted.', m: 'AUTH: PENDING' }
  ];
  var i = 0;
  var bar = document.getElementById('rsBootBarFill');
  var status = document.getElementById('rsBootStatusText');
  var metaL = document.getElementById('rsBootMetaLeft');
  var logEl = document.getElementById('rsBootLog');
  if (!bar || !status) return;

  function pushLog(msg) {
    if (!logEl) return;
    var line = document.createElement('div');
    line.className = 'rs-boot-log-line';
    line.textContent = '> ' + msg;
    logEl.appendChild(line);
    while (logEl.children.length > 6) logEl.removeChild(logEl.firstChild);
    logEl.scrollTop = logEl.scrollHeight;
  }

  function tick() {
    if (i >= steps.length) return;
    var s = steps[i];
    bar.style.width = s.p + '%';
    status.textContent = s.t;
    if (metaL && s.m) metaL.textContent = s.m;
    pushLog(s.t);
    i++;
    setTimeout(tick, 420 + Math.random() * 280);
  }

  pushLog('Power-on self-test passed');
  setTimeout(tick, 380);

  setTimeout(function () {
    window.location.href = '/entry';
  }, 4200);
})();
