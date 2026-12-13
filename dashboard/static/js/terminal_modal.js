(function(){
  var modal = document.getElementById('rsTermModal');
  var dialog = document.getElementById('rsTermModalDialog');
  var dock = document.getElementById('rsTermDockBtn');
  var head = document.getElementById('rsTermModalHead');
  var resizeEl = document.getElementById('rsTermResize');
  var minimized = false;

  function notify(title, body){
    try {
      if (typeof Notification !== 'undefined' && Notification.permission === 'granted') {
        new Notification(title, { body: body || '' });
      }
    } catch(e){}
  }
  function beepDone(){
    try {
      var Ctx = window.AudioContext || window.webkitAudioContext;
      if (!Ctx) return;
      var ctx = new Ctx();
      function beep(freq, dur, delay){
        setTimeout(function(){
          var o = ctx.createOscillator();
          var g = ctx.createGain();
          o.type = 'sine';
          o.frequency.value = freq;
          g.gain.setValueAtTime(0.12, ctx.currentTime);
          g.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + dur);
          o.connect(g); g.connect(ctx.destination);
          o.start(); o.stop(ctx.currentTime + dur);
        }, delay);
      }
      beep(880, 0.12, 0);
      beep(660, 0.12, 160);
      beep(880, 0.12, 320);
      beep(660, 0.12, 480);
      beep(880, 0.12, 640);
      setTimeout(function(){ try{ ctx.close(); }catch(e){} }, 1200);
    } catch(e){}
  }

  function syncDockBlink(){
    if (!dock) return;
    var running = (typeof window.__rsTermBusy === 'boolean') ? window.__rsTermBusy : false;
    dock.classList.toggle('rs-term-dock-running', running);
    dock.style.display = (minimized || (modal && modal.classList.contains('rs-term-modal-open'))) ? 'flex' : (running ? 'flex' : 'none');
    if (modal && modal.classList.contains('rs-term-modal-open') && !minimized && dock) {
      dock.style.display = 'none';
    }
  }

  window.rsOpenTermModal = function(){
    if (!modal) return;
    minimized = false;
    modal.classList.add('rs-term-modal-open');
    modal.setAttribute('aria-hidden', 'false');
    if (dock) dock.style.display = 'none';
    if (typeof window.rsTermModalSetPage === 'function') window.rsTermModalSetPage('console');
    syncDockBlink();
    try {
      if (typeof Notification !== 'undefined' && Notification.permission === 'default') {
        Notification.requestPermission().catch(function(){});
      }
    } catch(e){}
  };

  window.rsMinimizeTermModal = function(){
    if (!modal) return;
    minimized = true;
    modal.classList.remove('rs-term-modal-open');
    modal.setAttribute('aria-hidden', 'true');
    if (dock) dock.style.display = 'flex';
    syncDockBlink();
  };

  window.rsRestoreTermModal = function(){
    if (!modal) return;
    minimized = false;
    modal.classList.add('rs-term-modal-open');
    modal.setAttribute('aria-hidden', 'false');
    if (dock) dock.style.display = 'none';
    syncDockBlink();
  };

  window.rsRequestCloseTermModal = function(){
    var running = (typeof window.__rsTermBusy === 'boolean') ? window.__rsTermBusy : false;
    if (running) {
      var ok = confirm('A command is still running. Close the terminal window anyway? The task will continue in the background until it finishes.');
      if (!ok) return;
    }
    if (modal) {
      modal.classList.remove('rs-term-modal-open');
      modal.setAttribute('aria-hidden', 'true');
    }
    minimized = false;
    syncDockBlink();
  };

  window.rsTermModalNotifyDone = function(){
    notify('Rocky Shield', 'Process finished. Review the summary in the terminal window.');
    beepDone();
  };

  window.rsTermModalSyncBusy = function(running){
    window.__rsTermBusy = !!running;
    syncDockBlink();
  };

  window.rsTermModalSetScanState = function(phase, label, code){
    var phaseEl = document.getElementById('rsTermPhaseLabel');
    var steps = ['idle','prep','run','done'];
    steps.forEach(function(s){
      var el = document.getElementById('rsTermStep_' + s);
      if (!el) return;
      el.classList.toggle('is-active', s === phase);
      el.classList.toggle('is-done', (phase === 'done' && (s === 'prep' || s === 'run')) || (phase === 'run' && s === 'prep'));
    });
    if (phaseEl) phaseEl.textContent = label || (phase === 'run' ? 'Running…' : phase === 'done' ? 'Complete' : 'Idle');
    var codeEl = document.getElementById('rsTermExitCode');
    if (codeEl) codeEl.textContent = (typeof code === 'number') ? ('Exit ' + code) : '';
    if (phase === 'run' && typeof window.rsTermModalSetPage === 'function') window.rsTermModalSetPage('scan');
    if (phase === 'done' && typeof window.rsTermModalSetPage === 'function') window.rsTermModalSetPage('summary');
  };

  window.rsTermModalSetPage = function(page){
    var pConsole = document.getElementById('rsTermPageConsole');
    var pScan = document.getElementById('rsTermPageScan');
    var pSum = document.getElementById('rsTermPageSummary');
    if (pConsole) pConsole.style.display = page === 'console' ? 'block' : 'none';
    if (pScan) pScan.style.display = page === 'scan' ? 'block' : 'none';
    if (pSum) pSum.style.display = page === 'summary' ? 'block' : 'none';
    var bC = document.getElementById('rsTermTabConsole');
    var bS = document.getElementById('rsTermTabScan');
    var bM = document.getElementById('rsTermTabSummary');
    if (bC) bC.classList.toggle('active', page === 'console');
    if (bS) bS.classList.toggle('active', page === 'scan');
    if (bM) bM.classList.toggle('active', page === 'summary');
  };

  // Drag
  if (head && dialog && modal) {
    var dragging = false, sx, sy, sl, st;
    head.addEventListener('mousedown', function(e){
      if (e.target.closest('button')) return;
      dragging = true;
      var r = dialog.getBoundingClientRect();
      sx = e.clientX; sy = e.clientY;
      sl = r.left; st = r.top;
      dialog.style.position = 'fixed';
      dialog.style.left = sl + 'px';
      dialog.style.top = st + 'px';
      dialog.style.right = 'auto';
      dialog.style.bottom = 'auto';
      dialog.style.margin = '0';
      e.preventDefault();
    });
    document.addEventListener('mousemove', function(e){
      if (!dragging) return;
      dialog.style.left = (sl + (e.clientX - sx)) + 'px';
      dialog.style.top = (st + (e.clientY - sy)) + 'px';
    });
    document.addEventListener('mouseup', function(){ dragging = false; });
  }

  // Resize
  if (resizeEl && dialog) {
    var resizing = false, rsx, rsy, rw, rh;
    resizeEl.addEventListener('mousedown', function(e){
      resizing = true;
      rsx = e.clientX; rsy = e.clientY;
      var r = dialog.getBoundingClientRect();
      rw = r.width; rh = r.height;
      dialog.style.width = rw + 'px';
      dialog.style.height = rh + 'px';
      e.preventDefault();
    });
    document.addEventListener('mousemove', function(e){
      if (!resizing) return;
      var nw = Math.max(360, rw + (e.clientX - rsx));
      var nh = Math.max(280, rh + (e.clientY - rsy));
      dialog.style.width = nw + 'px';
      dialog.style.height = nh + 'px';
    });
    document.addEventListener('mouseup', function(){ resizing = false; });
  }

  syncDockBlink();
  setInterval(syncDockBlink, 600);
})();