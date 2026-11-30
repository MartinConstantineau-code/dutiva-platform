// The light and dark switch: the site follows the device until the visitor
// picks a theme, then keeps that choice in this browser only (never sent
// anywhere). It also lets Escape close the menu on a phone, which a
// <details> can't do alone. The one script on dutiva.ca (AGENTS.md, rule 4).
(function () {
  var root = document.documentElement;
  var key = 'dutiva-theme';
  try {
    var saved = localStorage.getItem(key);
    if (saved === 'light' || saved === 'dark') root.setAttribute('data-theme', saved);
  } catch (e) {}
  root.classList.add('js');

  function dark() {
    var t = root.getAttribute('data-theme');
    if (t) return t === 'dark';
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  }

  document.addEventListener('keydown', function (e) {
    if (e.key !== 'Escape') return;
    var menu = document.querySelector('details.menu[open]');
    if (!menu) return;
    menu.removeAttribute('open');
    menu.querySelector('summary').focus();
  });

  document.addEventListener('DOMContentLoaded', function () {
    var button = document.querySelector('.theme-toggle');
    if (!button) return;
    var sync = function () {
      button.setAttribute('aria-pressed', dark() ? 'true' : 'false');
    };
    sync();
    button.addEventListener('click', function () {
      var next = dark() ? 'light' : 'dark';
      root.setAttribute('data-theme', next);
      try {
        localStorage.setItem(key, next);
      } catch (e) {}
      sync();
    });
    window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', sync);
  });
})();
