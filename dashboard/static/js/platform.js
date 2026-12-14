/* Rocky Shield — global platform chrome (eco mode) */
(function () {
  function injectEco() {
    var actions = document.querySelector('.rs-topstrip-actions');
    if (!actions || document.getElementById('rsEcoToggle')) return;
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

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', injectEco);
  } else {
    injectEco();
  }
})();
