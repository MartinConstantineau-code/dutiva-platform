// The web app's offline shell (ADR-0008, decision 2): the app opens with
// no network, as the phone app does, because the vault is on the device.
//
// - VERSION and PRECACHE are filled in after each build by
//   tool/web_shell.dart (a hash of the built files, and what a cold start
//   needs). A new build is a new cache; the old one is dropped.
// - Pages: the network first, the cached app when offline. The page is
//   asked of the server itself, never the browser's HTTP cache, so its
//   headers (the Content-Security-Policy above all) are always the site's
//   current ones: a page kept from before a header changed would run a
//   new build under the old rules.
// - The app's own files: the cache first, filled on first use.
// - Anything from another origin (the product's server) is never touched:
//   the member's data goes through the core, not through this cache.
// - Push (ADR-0008, decision 3): pushes arrive with no payload, so
//   nothing about the member's record rides the wire. The words are fixed
//   here in the browser's language (the web's own reminder), one at a
//   time (tag-collapsed), silent; a tap opens or focuses the app.
'use strict';

const VERSION = 'dev';
const PRECACHE = [];
const CACHE = 'dutiva-wellness-' + VERSION;

self.addEventListener('install', (event) => {
  event.waitUntil(
    // From the server itself, never the browser's HTTP cache: a stale
    // copy would carry stale headers into the offline page.
    caches
      .open(CACHE)
      .then((cache) => cache.addAll(PRECACHE.map((url) => new Request(url, { cache: 'reload' }))))
      .then(() => self.skipWaiting()),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) {
        if (name.startsWith('dutiva-wellness-') && name !== CACHE) await caches.delete(name);
      }
      await self.clients.claim();
    })(),
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  if (request.mode === 'navigate') {
    event.respondWith(
      (async () => {
        try {
          // A redirect goes back to the page as it came (a page load
          // can't take a redirect another fetch followed); only a page
          // that loaded is kept for offline.
          const fresh = await fetch(request.url, {
            cache: 'no-store',
            credentials: 'same-origin',
            redirect: 'manual',
          });
          if (fresh.ok) {
            const cache = await caches.open(CACHE);
            cache.put('index.html', fresh.clone());
          }
          return fresh;
        } catch (e) {
          return (await caches.match('index.html', { cacheName: CACHE })) || Response.error();
        }
      })(),
    );
    return;
  }

  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE);
      const kept = await cache.match(request);
      if (kept) return kept;
      const fresh = await fetch(request);
      if (fresh.ok) cache.put(request, fresh.clone());
      return fresh;
    })(),
  );
});

self.addEventListener('push', (event) => {
  const fr = (self.navigator.language || 'en').toLowerCase().startsWith('fr');
  event.waitUntil(
    self.registration.showNotification('Mira', {
      body: fr
        ? 'La page du jour est prête quand vous l’êtes.'
        : 'Today’s page is ready when you are.',
      tag: 'dutiva-daily',
      renotify: false,
      silent: true,
      icon: 'icons/Icon-192.png',
    }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const target = new URL('./', self.location.href);
  event.waitUntil(
    (async () => {
      for (const client of await self.clients.matchAll({ type: 'window', includeUncontrolled: true })) {
        if (new URL(client.url).origin === target.origin) {
          await client.focus();
          return;
        }
      }
      await self.clients.openWindow(target.href);
    })(),
  );
});
