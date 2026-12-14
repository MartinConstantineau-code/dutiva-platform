// The page's own start-up, in a file so the site can forbid inline script
// (its Content-Security-Policy allows only scripts from its own origin).
(function () {
  'use strict';

  // When the first frame drew, for measuring startup; kept in the page,
  // sent nowhere.
  addEventListener('flutter-first-frame', function () {
    self.dutivaFirstFrameMs = performance.now();
  });

  // Android browsers can hand a page back from another app while the web
  // engine still has the keyboard-height viewport it measured as the
  // keyboard closed; the form under a fixed bar can then collapse to
  // nothing. The engine measures again on visualViewport's resize event,
  // but the browser does not always fire that event for the restoration
  // that happened while the page was hidden. The restoration can also be
  // missed while the page stays visible: the keyboard closes, the browser's
  // own bars move, or a same-document navigation replaces the page. Nudge
  // the engine through each: the event changes nothing itself, it only
  // makes the engine measure the viewport already there. Repeat while the
  // browser finishes bringing the keyboard and its own bars back.
  function measureViewportAgain() {
    try {
      if (self.visualViewport) {
        visualViewport.dispatchEvent(new Event('resize'));
      } else {
        dispatchEvent(new Event('resize'));
      }
    } catch (e) {
      // A browser that refuses the synthetic event simply keeps its own.
    }
  }
  function measureViewportSoon() {
    if (document.hidden) return;
    measureViewportAgain();
    [100, 400, 1000].forEach(function (ms) {
      setTimeout(function () {
        if (!document.hidden) measureViewportAgain();
      }, ms);
    });
  }
  document.addEventListener('visibilitychange', measureViewportSoon);
  document.addEventListener('focusin', measureViewportSoon, true);
  document.addEventListener('focusout', measureViewportSoon, true);
  addEventListener('pageshow', measureViewportSoon);
  addEventListener('flutter-first-frame', measureViewportSoon);
  addEventListener('popstate', measureViewportSoon);
  addEventListener('resize', function (event) {
    if (event.isTrusted && self.visualViewport) measureViewportAgain();
  });
  try {
    ['pushState', 'replaceState'].forEach(function (method) {
      var original = history[method];
      history[method] = function () {
        var result = original.apply(this, arguments);
        measureViewportSoon();
        return result;
      };
    });
  } catch (e) {
    // A browser whose History object cannot be patched keeps the other nudges.
  }

  // The offline shell (web/sw.js, stamped by tool/web_shell.dart). The
  // page is its base href without the last slash (`/app`: the site drops
  // trailing slashes), so the worker's scope is that, not the worker's
  // own folder (`/app/`), which leaves the page itself outside it: no page
  // opened offline until 2026-11-28. The site allows the wider scope
  // (`Service-Worker-Allowed`); a server that doesn't (a local
  // `flutter run`) gets the folder's scope. A registration at the folder,
  // from before, controls nothing and is let go.
  if ('serviceWorker' in navigator) {
    addEventListener('load', function () {
      var sw = navigator.serviceWorker;
      var folder = new URL('.', document.baseURI);
      var scope = folder.pathname.length > 1 ? folder.pathname.replace(/\/$/, '') : '/';
      // Offline, the browser's own update check fails; the shell still serves.
      sw.register('sw.js', { scope: scope })
        .then(function () {
          if (scope === folder.pathname) return;
          return sw.getRegistration(folder.href).then(function (old) {
            if (old && old.scope === folder.href) return old.unregister();
          });
        })
        .catch(function () {
          return sw.register('sw.js').catch(function () {});
        });
    });
  }
})();
