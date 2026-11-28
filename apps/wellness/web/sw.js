// The web app's offline shell (ADR-0008, decision 2): the app opens with
// no network, as the phone app does, because the vault is on the device.
//
// - VERSION, RENDERER_VERSION and PRECACHE are filled in after each build
//   by tool/web_shell.dart (a hash of the built files, a hash of the
//   renderer's own files, and what a cold start needs). A new build is a
//   new cache; the old one is dropped.
// - The renderer (`canvaskit/`) has a cache of its own, named for its
//   files: the browser fetches its variant on first use, and a new build
//   of the app with the same renderer keeps it, so the app still opens
//   offline after an update. A new renderer is a new cache.
// - Pages: the network first, the cached app when offline. The page is
//   asked of the server itself, never the browser's HTTP cache, so its
//   headers (the Content-Security-Policy above all) are always the site's
//   current ones: a page kept from before a header changed would run a
//   new build under the old rules.
// - The app's own files: the network first (a "not modified" revalidation
//   when nothing changed), the cache when offline or after APP_WAIT ms. A
//   page fetched fresh must run the build it names: cache-first served the
//   new page with the previous build's code, so every member ran one build
//   behind after a deploy, and a browser that rarely visits far behind
//   (2026-11-20).
// - The renderer (`canvaskit/`): the cache first. Its cache is named for
//   its files, so it can't go stale.
// - The device's own models' runtimes (`ear/`, `mind/`, `june/`): never
//   touched; the browser's own HTTP cache keeps them. Their models are in
//   their workers' own storage (`transformers-cache`, the origin's private
//   file system), which survives new builds.
// - Mira's mind on this device (ADR-0018 amended): the app hands each
//   turn to Gemma's worker (device_ai.js, `mind/worker.js`) itself; no
//   call goes through this worker.
// - Anything from another origin (the product's server) is never touched:
//   the member's data goes through the core, not through this cache.
// - Sharing into the app (the manifest's share target, ADR-0002): the
//   shared text comes in the body of a POST, never in an address, so it
//   reaches no server log. It waits in its own cache (`dutiva-carry`) for
//   the page to take it once (dutiva_carry's CarryInbox), and the page
//   opens with a plain address.
// - Push (ADR-0008, decision 3): pushes arrive with no payload, so
//   nothing about the member's record rides the wire. The words are fixed
//   here in the browser's language (the web's own reminder), one at a
//   time (tag-collapsed), silent; a tap opens or focuses the app.
'use strict';

/** The app's folder (`/app/`): the scope may be the page itself (`/app`, boot.js). */
const BASE = self.registration.scope.replace(/\/?$/, '/');

const VERSION = 'dev';
const RENDERER_VERSION = 'dev';
const PRECACHE = [];
const CACHE = 'dutiva-wellness-' + VERSION;
const RENDERER = 'dutiva-wellness-renderer-' + RENDERER_VERSION;

/** How long the app's own files wait on the network before the cache answers. */
const APP_WAIT = 4000;
/** Where a shared text waits for the page; the page empties it. */
const CARRY = 'dutiva-carry';

/** The renderer's files, under the app's scope. */
function isRenderer(url) {
  return url.href.startsWith(new URL('canvaskit/', BASE).href);
}

/**
 * The device's own models' runtimes: the ear's (`ear/`, 15 MB, fetched
 * the first time the member dictates in the browser), Mira's mind's
 * (`mind/`) and June's (`june/`). Left to the browser's HTTP cache, as
 * the ear's was measured, and kept out of the shell's caches (a new build
 * of the app would otherwise fetch them again).
 */
function isOnDevice(url) {
  return ['ear/', 'mind/', 'june/'].some((dir) =>
    url.href.startsWith(new URL(dir, BASE).href),
  );
}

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
        if (name.startsWith('dutiva-wellness-') && name !== CACHE && name !== RENDERER) {
          await caches.delete(name);
        }
      }
      await self.clients.claim();
    })(),
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  if (request.method === 'POST' && url.searchParams.has('share-target')) {
    event.respondWith(
      (async () => {
        try {
          const form = await request.formData();
          const field = (name) => {
            const v = form.get(name);
            return typeof v === 'string' ? v.trim() : '';
          };
          // Plain text only, as on a phone: the text, or the address of
          // a shared page.
          const text = field('text') || field('url');
          if (text) {
            const box = await caches.open(CARRY);
            await box.put(
              new URL('carried', BASE).href,
              new Response(text, { headers: { 'content-type': 'text/plain; charset=utf-8' } }),
            );
          }
        } catch (e) {
          // Nothing kept: the app opens as usual.
        }
        return Response.redirect(self.registration.scope, 303);
      })(),
    );
    return;
  }
  if (request.method !== 'GET' || isOnDevice(url)) return;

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
      if (isRenderer(url)) {
        const renderer = await caches.open(RENDERER);
        const rendered = (await renderer.match(request)) || (await cache.match(request));
        if (rendered) return rendered;
        const fresh = await fetch(request);
        if (fresh.ok) renderer.put(request, fresh.clone());
        return fresh;
      }
      // The network first, the cache when it fails or is slow; a late
      // answer still refreshes the cache for next time.
      const network = fetch(request).then((fresh) => {
        if (fresh.ok) cache.put(request, fresh.clone());
        return fresh;
      });
      const kept = cache.match(request);
      try {
        const fresh = await Promise.race([
          network,
          new Promise((_, fail) => setTimeout(() => fail(new Error('slow')), APP_WAIT)),
        ]);
        if (fresh.ok) return fresh;
        return (await kept) || fresh;
      } catch (e) {
        const cached = await kept;
        if (cached) return cached;
        return network;
      }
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
  // Only this app's own window: another page on the same site (the
  // landing pages, the staff console) is never the one focused.
  const scope = self.registration.scope;
  event.waitUntil(
    (async () => {
      for (const client of await self.clients.matchAll({ type: 'window', includeUncontrolled: true })) {
        if (client.url.startsWith(scope)) {
          await client.focus();
          return;
        }
      }
      await self.clients.openWindow(scope);
    })(),
  );
});
