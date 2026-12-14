/* ROCKY SHIELD v5.2 — Live command center telemetry + eco throttle */
(function () {
  function $(id) { return document.getElementById(id); }

  function setText(id, value) {
    var el = $(id);
    if (!el) return;
    if (el.textContent !== String(value)) {
      el.textContent = value;
      el.classList.add('tick');
      setTimeout(function () { el.classList.remove('tick'); }, 220);
    }
  }

  function setWidth(id, pct) {
    var el = $(id);
    if (el) el.style.width = Math.max(0, Math.min(100, pct)) + '%';
  }

  function severityClass(sev) {
    sev = String(sev || 'info').toLowerCase();
    if (sev === 'critical' || sev === 'high' || sev === 'medium' || sev === 'low' || sev === 'info') return sev;
    return 'info';
  }

  function renderEvents(events) {
    var feed = $('rsThreatFeed');
    if (!feed) return;
    if (!events || !events.length) {
      feed.innerHTML = '<div class="rs-cc-empty">No live threats. Monitor is watching.</div>';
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

    if (m.memory_used && m.memory_total) {
      setText('rsRamSub', m.memory_used + ' / ' + m.memory_total);
    } else {
      setText('rsRamSub', 'used');
    }
    if (m.disk_used && m.disk_total) {
      setText('rsDiskSub', m.disk_used + ' / ' + m.disk_total);
    } else {
      setText('rsDiskSub', 'volume');
    }

    var netEl = $('rsNetVal');
    var netSub = $('rsNetSub');
    if (netEl) {
      if (m.offline === true) {
        netEl.textContent = 'OFF';
        if (netSub) netSub.textContent = 'air-gapped';
      } else {
        netEl.textContent = 'ON';
        if (netSub) netSub.textContent = 'local';
      }
    }

    var procs = m.process_count || m.processes || m.proc_count;
    if (procs != null) setText('rsProcVal', String(procs));

    var health = 100;
    if (cpu > 85) health -= 18; else if (cpu > 70) health -= 10; else if (cpu > 55) health -= 5;
    if (ram > 92) health -= 18; else if (ram > 80) health -= 10; else if (ram > 65) health -= 5;
    if (disk > 95) health -= 12; else if (disk > 88) health -= 6;
    health = Math.max(0, Math.min(100, health));
    setText('rsHealthScore', String(health));
    setText('rsHeroScore', String(health));
    setText('rsHealthSub', health >= 85 ? 'stable' : (health >= 65 ? 'elevated' : 'stressed'));
  }

  async function tick() {
    try {
      var postureRes = await fetch('/api/posture', { credentials: 'same-origin' });
      if (postureRes.ok) applyPosture(await postureRes.json());
    } catch (e) {}
    try {
      var metricsRes = await fetch('/api/metrics', { credentials: 'same-origin' });
      if (metricsRes.ok) applyMetrics(await metricsRes.json());
    } catch (e) {}
  }

  var stripToggle = $('rsScanStripToggle');
  if (stripToggle) {
    stripToggle.addEventListener('click', function () {
      var strip = $('rsScanStrip');
      if (!strip) return;
      var open = strip.classList.toggle('expanded');
      stripToggle.textContent = open ? 'Hide details' : 'Show details';
      stripToggle.setAttribute('aria-expanded', open ? 'true' : 'false');
    });
  }

  var liveTimer = null;
  var liveMs = document.body.classList.contains('rs-eco') ? 8000 : 2500;

  function startLive(ms) {
    liveMs = ms || liveMs;
    if (liveTimer) clearInterval(liveTimer);
    tick();
    liveTimer = setInterval(tick, liveMs);
  }

  window.rsSetLiveInterval = function (ms) {
    startLive(ms || 2500);
  };

  startLive(liveMs);
})();
