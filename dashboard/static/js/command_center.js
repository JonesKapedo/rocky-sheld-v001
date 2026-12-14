/* Rocky Shield — Command Center live layer */
(function () {
  function $(id) { return document.getElementById(id); }
  function setText(id, value) {
    var el = $(id);
    if (el) el.textContent = value;
  }
  function setWidth(id, pct) {
    var el = $(id);
    if (!el) return;
    var n = Math.max(0, Math.min(100, Number(pct) || 0));
    el.style.width = n + '%';
  }
  function severityClass(sev) {
    sev = String(sev || 'info').toLowerCase();
    if (sev === 'critical' || sev === 'high') return 'HIGH';
    if (sev === 'medium' || sev === 'warn') return 'MED';
    return 'LOW';
  }

  function renderEvents(events) {
    var feed = $('rsThreatFeed');
    if (!feed) return;
    if (!events || !events.length) {
      feed.innerHTML = '<div class="rs-cc-empty">No active threats. Realtime agent is watching.</div>';
      return;
    }
    feed.innerHTML = events.map(function (e) {
      var sev = severityClass(e.severity);
      var action = e.action || 'event';
      var summary = e.summary || e.name || 'Threat event';
      var meta = [e.category, e.name, e.pid ? ('PID ' + e.pid) : ''].filter(Boolean).join(' · ');
      var ts = (e.ts || '').replace('T', ' ').slice(0, 19);
      return (
        '<article class="rs-cc-event">' +
          '<span class="rs-cc-sev ' + sev + '">' + sev + '</span>' +
          '<div class="rs-cc-event-body">' +
            '<strong>' + action.toUpperCase() + ' — ' + summary + '</strong>' +
            '<span>' + meta + '</span>' +
          '</div>' +
          '<time>' + ts + '</time>' +
        '</article>'
      );
    }).join('');
  }

  function applyPosture(data) {
    if (!data) return;
    var threat = data.threat || {};
    var level = threat.level || 'LOW';
    var score = typeof threat.score === 'number' ? threat.score : 0;

    var lvlEl = $('rsThreatLevel');
    if (lvlEl) {
      lvlEl.textContent = level;
      lvlEl.className = 'rs-cc-threat-level ' + level;
    }
    setWidth('rsThreatMeterFill', score);
    setText('rsThreatScore', String(score));

    var mon = !!data.monitor;
    var ak = !!data.autokill;
    var monDot = $('rsMonDot');
    var akDot = $('rsAkDot');
    if (monDot) monDot.className = 'dot ' + (mon ? 'on' : '');
    if (akDot) akDot.className = 'dot ' + (ak ? 'armed' : '');
    setText('rsMonLabel', mon ? 'Monitor ON' : 'Monitor OFF');
    setText('rsAkLabel', ak ? 'Auto-kill ARMED' : 'Auto-kill OFF');
    setText('rsArmedLabel', (mon && ak) ? 'Protection ARMED' : 'Protection passive');

    var sideMon = $('rsSideMon');
    if (sideMon) {
      sideMon.textContent = mon ? 'ON' : 'OFF';
      sideMon.className = mon ? 'on' : 'off';
    }
    var sideAk = $('rsSideAk');
    if (sideAk) {
      sideAk.textContent = ak ? 'ARMED' : 'OFF';
      sideAk.className = ak ? 'on' : 'off';
    }

    var pwr = $('rsShieldPowerBtn');
    if (pwr) {
      pwr.classList.toggle('rs-power-on', mon);
      pwr.classList.toggle('rs-power-off', !mon);
      pwr.title = mon ? 'Shield ON — click to stop monitor' : 'Shield OFF — click to start monitor';
    }

    if (typeof window.rsSetShieldPowerClass === 'function') {
      window.rsSetShieldPowerClass(mon);
    }

    var live = $('rsLiveDot');
    if (live) live.className = 'rs-live-dot' + (mon ? '' : ' off');
    var liveLbl = $('rsLiveLabel');
    if (liveLbl) liveLbl.textContent = mon ? 'LIVE' : 'HALTED';
    var pulse = $('rsLivePulse');
    if (pulse) pulse.className = 'pulse' + (mon ? '' : ' off');
    var chip = $('rsLiveChipText');
    if (chip) chip.textContent = mon ? 'LIVE' : 'IDLE';

    renderEvents(data.events || []);
  }

  function applyMetrics(m) {
    if (!m) return;
    var cpu = Math.round(m.cpu_percent || m.cpu || 0);
    var ram = Math.round(m.memory_percent || m.ram_percent || m.memory || 0);
    var disk = Math.round(m.disk_percent || m.disk || 0);

    setText('rsCpuVal', cpu + '%');
    setText('rsRamVal', ram + '%');
    setText('rsDiskVal', disk + '%');
    setWidth('rsCpuBar', cpu);
    setWidth('rsRamBar', ram);
    setWidth('rsDiskBar', disk);

    setText('rsCpuVal2', cpu + '%');
    setText('rsRamVal2', ram + '%');
    setText('rsDiskVal2', disk + '%');
    setWidth('rsCpuBar2', cpu);
    setWidth('rsRamBar2', ram);
    setWidth('rsDiskBar2', disk);

    if (typeof m.process_count !== 'undefined') {
      setText('rsProcVal', String(m.process_count));
      setText('rsProcSub', 'active');
    }
    if (typeof m.load_1m !== 'undefined' && m.load_1m !== null) {
      setText('rsLoadVal', String(m.load_1m));
    }
    if (m.uptime_seconds) {
      var s = m.uptime_seconds;
      var d = Math.floor(s / 86400);
      var h = Math.floor((s % 86400) / 3600);
      var mi = Math.floor((s % 3600) / 60);
      setText('rsUpVal', d > 0 ? (d + 'd ' + h + 'h') : (h + 'h ' + mi + 'm'));
    }
    if (m.network_recv != null) {
      var mb = (Number(m.network_recv) / (1024 * 1024)).toFixed(1);
      setText('rsNetVal', mb + 'MB');
      setText('rsNetSub', 'recv total');
    }

    if (m.memory_used_gb != null && m.memory_total_gb != null) {
      setText('rsRamSub', m.memory_used_gb + ' / ' + m.memory_total_gb + ' GB');
    }
  }

  async function fetchJSON(url) {
    var r = await fetch(url, { credentials: 'same-origin' });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    return r.json();
  }

  async function tick() {
    try {
      var posture = await fetchJSON('/api/posture');
      applyPosture(posture);
    } catch (e) {}
    try {
      var metrics = await fetchJSON('/api/metrics');
      applyMetrics(metrics);
    } catch (e) {}
  }

  tick();
  setInterval(tick, 3000);
})();
