// Installing the web app from inside it (ADR-0008, decision 2; AGENTS.md,
// self-serve): the browser's own install prompt, kept until the member
// asks for it. Browsers without one (Safari) install from their Share
// menu; the app says how.
(function () {
  'use strict';

  var held = null;
  var listeners = [];

  function changed() {
    listeners.forEach(function (f) { try { f(); } catch (e) { /* a closed view */ } });
  }

  addEventListener('beforeinstallprompt', function (event) {
    event.preventDefault();
    held = event;
    changed();
  });

  addEventListener('appinstalled', function () {
    held = null;
    changed();
  });

  self.dutivaInstall = {
    /** Running as the installed app, in its own window. */
    installed: function () {
      return matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
    },
    /** The browser offers its install prompt now. */
    available: function () { return held !== null; },
    /** Shows the browser's prompt; 'accepted', 'dismissed' or 'unavailable'. */
    prompt: async function () {
      if (!held) return 'unavailable';
      var event = held;
      held = null;
      event.prompt();
      var choice = await event.userChoice;
      changed();
      return choice.outcome;
    },
    /** Calls back when either of the above may have changed. */
    listen: function (f) { listeners.push(f); },
  };
})();
