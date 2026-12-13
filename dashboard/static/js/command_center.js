/* ROCKY SHIELD v5 — Live command center telemetry + threat feed */
(function () {
  function $(id) { return document.getElementById(id); }

  function setText(id, value) {
    var el = $(id);
    if (el) el.textContent = value;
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

    var health = 100;
    if (cpu > 80) health -= 15; else if (cpu > 60) health -= 8;
    if (ram > 90) health -= 15; else if (ram > 75) health -= 8;
    setText('rsHealthScore', String(Math.max(0, health)));
    setWidth('rsHealthRingProxy', health);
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

  tick();
  setInterval(tick, 3000);
})();
