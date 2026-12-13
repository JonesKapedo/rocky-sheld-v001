(function () {
  // Clock
  function tickClock() {
    var el = document.getElementById('deckClock');
    if (!el) return;
    var d = new Date();
    var pad = function (n) { return n < 10 ? '0' + n : '' + n; };
    el.textContent = pad(d.getHours()) + ':' + pad(d.getMinutes()) + ':' + pad(d.getSeconds());
  }
  tickClock();
  setInterval(tickClock, 1000);

  // Navigation transitions
  document.querySelectorAll('a[data-nav]').forEach(function (a) {
    a.addEventListener('click', function (e) {
      var href = a.getAttribute('href');
      if (!href || href.charAt(0) !== '/' || a.classList.contains('active')) return;
      e.preventDefault();
      var ov = document.getElementById('pageTransition');
      if (ov) ov.classList.add('active');
      setTimeout(function () { window.location.href = href; }, 320);
    });
  });

  // Switch keyboard accessibility
  document.querySelectorAll('.switch[role="switch"]').forEach(function (sw) {
    sw.addEventListener('keydown', function (e) {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        sw.click();
      }
    });
  });

  // Update flask indicators and progress bars with color coding
  function updateFlaskAndBars(healthValue, cpuValue, ramValue, diskValue, threatLevel) {
    // Health flask
    var healthLiquid = document.getElementById('healthLiquid');
    var healthValueEl = document.getElementById('healthValue');
    if (healthLiquid && healthValueEl) {
      healthLiquid.style.height = healthValue + '%';
      healthValueEl.textContent = healthValue;
      
      // Color based on health
      healthLiquid.classList.remove('warning', 'critical');
      if (healthValue < 50) {
        healthLiquid.classList.add('critical');
      } else if (healthValue < 75) {
        healthLiquid.classList.add('warning');
      }
    }

    // Threat flask
    var threatLiquid = document.getElementById('threatLiquid');
    var threatValueEl = document.getElementById('threatValue');
    if (threatLiquid && threatValueEl) {
      var threatLevels = { 'LOW': 20, 'MEDIUM': 50, 'HIGH': 75, 'CRITICAL': 95 };
      var threatHeight = threatLevels[threatLevel] || 20;
      threatLiquid.style.height = threatHeight + '%';
      threatValueEl.textContent = threatLevel;
      
      // Color based on threat
      threatLiquid.classList.remove('warning', 'critical');
      if (threatLevel === 'CRITICAL' || threatLevel === 'HIGH') {
        threatLiquid.classList.add('critical');
      } else if (threatLevel === 'MEDIUM') {
        threatLiquid.classList.add('warning');
      }
    }

    // Progress bars with color coding
    function updateProgressBar(barId, value) {
      var bar = document.getElementById(barId);
      if (!bar) return;
      
      bar.style.width = value + '%';
      bar.classList.remove('excellent', 'good', 'fair', 'poor', 'critical');
      
      if (value < 25) {
        bar.classList.add('excellent');
      } else if (value < 50) {
        bar.classList.add('good');
      } else if (value < 75) {
        bar.classList.add('fair');
      } else if (value < 90) {
        bar.classList.add('poor');
      } else {
        bar.classList.add('critical');
      }
    }

    updateProgressBar('cpuBar', cpuValue);
    updateProgressBar('ramBar', ramValue);
    updateProgressBar('diskBar', diskValue);
    updateProgressBar('netBar', 20); // Default for net
  }

  // Memory optimization: Use passive event listeners where possible
  window.addEventListener('scroll', function() {}, { passive: true });

  // Expose update function for external use (legacy)
  window.updateDashboardMetrics = function(h, c, r, d, t){
    updateFlaskAndBars(h, c, r, d, t);
  };
})();
