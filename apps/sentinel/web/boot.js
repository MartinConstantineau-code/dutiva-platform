// The page's own start-up, in a file so the site can forbid inline script
// (its Content-Security-Policy allows only scripts from its own origin).
(function () {
  'use strict';

  // When the first frame drew, for measuring startup; kept in the page,
  // sent nowhere.
  addEventListener('flutter-first-frame', function () {
    self.dutivaFirstFrameMs = performance.now();
  });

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
