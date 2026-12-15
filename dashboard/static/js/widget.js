/**
 * ROCKY SHIELD — Y-formation widget controller
 * Works on dashboard embed and standalone /widget page.
 */
(function () {
  function $(id) { return document.getElementById(id); }

  function run(cmd) {
    try {
      if (typeof window.rsTermDockPrepare === 'function') window.rsTermDockPrepare(cmd);
    } catch (e) {}
    if (typeof window.runCmd === 'function') {
      window.runCmd(cmd);
      return true;
    }
    if (window.io && typeof io === 'function') {
      try {
        var s = io({ transports: ['websocket', 'polling'] });
        s.emit('run_command', { command: cmd });
        return true;
      } catch (err) {
        console.warn(err);
      }
    }
    // Fallback: HTTP if exposed
    fetch('/api/widget/action', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: cmd })
    }).catch(function () {});
    return false;
  }

  function setNodeState(el, state) {
    if (!el) return;
    el.classList.remove('is-on', 'is-warn', 'is-danger', 'is-busy');
    if (state) el.classList.add(state);
  }

  function healthFromThreat(t) {
    t = t || {};
    var score = typeof t.score === 'number' ? t.score : 0;
    var health = Math.max(0, Math.min(100, 100 - score));
    // Boost slightly when fully armed with low threats
    if (t.monitor && t.autokill && score < 15) health = Math.min(100, health + 5);
    return health;
  }

  function applyPosture(data) {
    var root = $('rsYWidget');
    if (!root) return;
    var mon = !!(data.monitor);
    var ak = !!(data.autokill);
    var threat = data.threat || {};
    var kills = (data.kills_tail && data.kills_tail.length) || threat.recent_events || 0;
    if (typeof data.kill_count === 'number') kills = data.kill_count;

    root.classList.toggle('rs-y-live', mon);

    var core = $('rsYCore');
    var coreMeta = $('rsYCoreMeta');
    setNodeState(core, mon ? 'is-on' : null);
    if (coreMeta) coreMeta.textContent = mon ? 'MONITOR ON' : 'MONITOR OFF';

    var akNode = $('rsYAutokill');
    var akMeta = $('rsYAutokillMeta');
    setNodeState(akNode, ak ? 'is-on' : null);
    if (akMeta) akMeta.textContent = ak ? ('ARMED · ' + kills + ' hits') : ('DISARMED · ' + kills);

    var health = healthFromThreat(threat);
    var hNode = $('rsYHealth');
    var hMeta = $('rsYHealthMeta');
    var hVal = $('rsYHealthVal');
    if (hVal) hVal.textContent = health + '%';
    if (health >= 85) setNodeState(hNode, 'is-on');
    else if (health >= 55) setNodeState(hNode, 'is-warn');
    else setNodeState(hNode, 'is-danger');
    if (hMeta) {
      var lvl = threat.level || (health >= 85 ? 'LOW' : health >= 55 ? 'MEDIUM' : 'HIGH');
      hMeta.textContent = 'THREAT ' + lvl;
    }

    var footL = $('rsYFootL');
    var footR = $('rsYFootR');
    if (footL) footL.textContent = mon ? 'nerves LIVE' : 'nerves idle';
    if (footR) footR.textContent = (data.timestamp || '').slice(11, 19) || '—';
  }

  async function refresh() {
    try {
      var r = await fetch('/api/posture', { credentials: 'same-origin' });
      if (!r.ok) return;
      var j = await r.json();
      // kill count from kills_tail length is approximate; try threat feed
      try {
        var t = await fetch('/api/threats', { credentials: 'same-origin' });
        if (t.ok) {
          var tj = await t.json();
          j.threat = tj.threat || j.threat;
        }
      } catch (e) {}
      applyPosture(j);
    } catch (e) {}
  }

  function bind() {
    var scan = $('rsYScan');
    if (scan && !scan.dataset.bound) {
      scan.dataset.bound = '1';
      scan.addEventListener('click', function () {
        setNodeState(scan, 'is-busy');
        run('shield quick');
        setTimeout(function () { setNodeState(scan, null); refresh(); }, 1200);
      });
    }

    var ak = $('rsYAutokill');
    if (ak && !ak.dataset.bound) {
      ak.dataset.bound = '1';
      ak.addEventListener('click', function () {
        var armed = ak.classList.contains('is-on');
        run(armed ? 'shield autokill off' : 'shield autokill on');
        setTimeout(refresh, 800);
      });
    }

    var core = $('rsYCore');
    if (core && !core.dataset.bound) {
      core.dataset.bound = '1';
      core.addEventListener('click', function () {
        var on = core.classList.contains('is-on');
        if (typeof window.toggleMonitor === 'function') {
          window.toggleMonitor();
        } else {
          run(on ? 'shield stop' : 'shield start');
        }
        setTimeout(refresh, 900);
      });
    }

    var health = $('rsYHealth');
    if (health && !health.dataset.bound) {
      health.dataset.bound = '1';
      health.addEventListener('click', function () {
        // Health node: if not 100%, trigger quick response
        var val = parseInt(($('rsYHealthVal') || {}).textContent || '100', 10);
        if (val < 100) {
          setNodeState(health, 'is-busy');
          run('shield quick');
          if (!$('rsYAutokill') || !$('rsYAutokill').classList.contains('is-on')) {
            run('shield autokill on');
          }
          if (!$('rsYCore') || !$('rsYCore').classList.contains('is-on')) {
            run('shield start');
          }
          setTimeout(function () { refresh(); }, 1500);
        } else {
          refresh();
        }
      });
    }
  }

  function init() {
    if (!$('rsYWidget')) return;
    bind();
    refresh();
    setInterval(refresh, 4000);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();

  window.rsYWidgetRefresh = refresh;
})();
