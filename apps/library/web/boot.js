// The page's own start-up, in a file so the site can forbid inline script
// (its Content-Security-Policy allows only scripts from its own origin).
(function () {
  'use strict';

  // When the first frame drew, for measuring startup; kept in the page,
  // sent nowhere.
  addEventListener('flutter-first-frame', function () {
    self.dutivaFirstFrameMs = performance.now();
  });

  // The offline shell (web/sw.js, stamped by tool/web_shell.dart), scoped
  // to wherever the app is served (its base href).
  if ('serviceWorker' in navigator) {
    addEventListener('load', function () {
      // Offline, the browser's own update check fails; the shell still serves.
      navigator.serviceWorker.register('sw.js').catch(function () {});
    });
  }
})();
