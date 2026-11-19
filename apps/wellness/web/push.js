// Reminders in the browser (ADR-0008, decision 3): this browser's push
// subscription. The page asks for permission, subscribes with the
// product's public VAPID key, and hands the address and its keys to the
// app, which keeps them through the core (portal_push_subscriptions).
// The push itself carries no words (sw.js).
(function () {
  'use strict';

  function bytes(b64) {
    var pad = '='.repeat((4 - (b64.length % 4)) % 4);
    var raw = atob(b64.replace(/-/g, '+').replace(/_/g, '/') + pad);
    var out = new Uint8Array(raw.length);
    for (var i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
    return out;
  }

  function b64(buffer) {
    var s = '';
    new Uint8Array(buffer).forEach(function (b) { s += String.fromCharCode(b); });
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  self.dutivaPush = {
    /** This browser can receive reminders (on iPhone, once installed). */
    supported: function () {
      return 'serviceWorker' in navigator && 'PushManager' in self && 'Notification' in self;
    },

    /** 'granted', 'denied' or 'default'. */
    permission: function () {
      return self.Notification ? Notification.permission : 'denied';
    },

    /**
     * Asks permission, subscribes, and returns [endpoint, p256dh, auth];
     * an empty list when the member or the browser refused.
     */
    subscribe: async function (vapid) {
      if (await Notification.requestPermission() !== 'granted') return [];
      var reg = await navigator.serviceWorker.ready;
      var sub = (await reg.pushManager.getSubscription()) ||
        (await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(vapid) }));
      var key = sub.getKey('p256dh');
      var auth = sub.getKey('auth');
      if (!key || !auth) return [];
      return [sub.endpoint, b64(key), b64(auth)];
    },

    /** Whether this browser holds a subscription already. */
    subscribed: async function () {
      var reg = await navigator.serviceWorker.getRegistration();
      return !!(reg && (await reg.pushManager.getSubscription()));
    },

    /** Ends this browser's subscription; its address, or '' if none. */
    unsubscribe: async function () {
      var reg = await navigator.serviceWorker.getRegistration();
      var sub = reg && (await reg.pushManager.getSubscription());
      if (!sub) return '';
      var endpoint = sub.endpoint;
      await sub.unsubscribe().catch(function () {});
      return endpoint;
    },
  };
})();
