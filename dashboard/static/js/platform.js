/* Rocky Shield — global platform chrome */
(function () {
  function injectEco() {
    var actions = document.querySelector('.rs-topstrip-actions');
    if (!actions) return;

    if (!document.getElementById('rsLiveDot')) {
      var live = document.createElement('span');
      live.className = 'rs-cc-pill';
      live.style.gap = '6px';
      live.innerHTML = '<span class="rs-live-dot" id="rsLiveDot"></span><span id="rsLiveLabel">LIVE</span>';
      actions.insertBefore(live, actions.firstChild);
    }

    if (!document.getElementById('rsEcoToggle')) {
      var btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'rs-eco-toggle';
      btn.id = 'rsEcoToggle';
      btn.title = document.body.classList.contains('rs-eco')
        ? 'Exit background mode'
        : 'Background mode — lower battery & memory';
      btn.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg>';
      btn.addEventListener('click', function (e) {
        e.preventDefault();
        var on = window.rsToggleEco && window.rsToggleEco();
        btn.title = on ? 'Exit background mode' : 'Background mode — lower battery & memory';
      });
      actions.appendChild(btn);
    }
  }

  function injectProcCard() {
    var strip = document.getElementById('rsDiagStrip');
    if (!strip || document.getElementById('rsProcVal')) return;
    var healthCard = null;
    strip.querySelectorAll('.rs-diag-card').forEach(function (c) {
      var lab = c.querySelector('.label');
      if (lab && /health/i.test(lab.textContent || '')) healthCard = c;
    });
    var card = document.createElement('div');
    card.className = 'rs-diag-card';
    card.innerHTML = '<div class="label">Processes</div><div class="value" id="rsProcVal">—</div><div class="sub">tracked</div>';
    if (healthCard) strip.insertBefore(card, healthCard);
    else strip.appendChild(card);
  }

  function boot() {
    injectEco();
    injectProcCard();
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
})();
