// The web app's offline shell (ADR-0008, decision 2): the app opens with
// no network, as the phone app does, because the vault is on the device.
//
// - VERSION, RENDERER_VERSION and PRECACHE are filled in after each build
//   by tool/web_shell.dart (a hash of the built files, a hash of the
//   renderer's own files, and what a cold start needs). A new build is a
//   new cache; one no open client uses is dropped. The cache is invisible
//   until a completion marker is written after the whole precache.
// - The renderer (`canvaskit/`) has a cache of its own, named for its
//   files: the browser fetches its variant on first use, and a new build
//   of the app with the same renderer keeps it, so the app still opens
//   offline after an update. A new renderer is a new cache.
// - Pages: the network first, the cached app when offline. The page is
//   asked of the server itself, never the browser's HTTP cache, so its
//   headers (the Content-Security-Policy above all) are always the site's
//   current ones: a page kept from before a header changed would run a
//   new build under the old rules.
// - The app's own files: the cache for the page's build first, then the
//   network. A cache is used only after its whole precache is present,
//   and the page's stamped build chooses the cache, so a slow network or
//   an interrupted update can't mix two builds. Cache-first without this
//   check ran a fresh page with the previous build's code (2026-11-20);
//   a four-second network timeout could still do so (2026-12-03).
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
const PAGE_BUILDS = 'dutiva-wellness-page-builds';
const COMPLETE = self.location.origin + '/__dutiva_cache_complete';
const PAGE_BUILD = self.location.origin + '/__dutiva_page_build';
const CLIENT_BUILD = self.location.origin + '/__dutiva_client_build/';
const clientBuilds = new Map();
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


/** The build named by a page, or null when the page is not stamped. */
function pageBuild(html) {
  const match = html.match(/<meta name="dutiva-build" content="([^"]+)"/);
  return match ? match[1] : null;
}

function buildCacheName(version) {
  return 'dutiva-wellness-' + version;
}

/** The last page build this worker saw. A full cache must not stop the page. */
async function writePageBuild(version) {
  try {
    const box = await caches.open(PAGE_BUILDS);
    await box.put(PAGE_BUILD, new Response(version));
  } catch (e) {
    // Offline support degrades; the page itself is still good.
  }
}

/** Keep a response when there is room; the network answer is still good without it. */
async function keepResponse(cache, request, response) {
  try {
    await cache.put(request, response);
  } catch (e) {
    // Offline support degrades; the response itself is still good.
  }
}

async function readPageBuild() {
  try {
    const box = await caches.open(PAGE_BUILDS);
    const kept = await box.match(PAGE_BUILD);
    return kept ? kept.text() : null;
  } catch (e) {
    return null;
  }
}

/** The build one client is running, so a second tab on another build does not move it. */
async function writeClientBuild(clientId, version) {
  if (!clientId) return;
  clientBuilds.set(clientId, version);
  try {
    const box = await caches.open(PAGE_BUILDS);
    await box.put(CLIENT_BUILD + clientId, new Response(version));
  } catch (e) {
    // Offline support degrades; the page itself is still good.
  }
}

async function readClientBuild(clientId) {
  if (!clientId) return null;
  const memory = clientBuilds.get(clientId);
  if (memory) return memory;
  try {
    const box = await caches.open(PAGE_BUILDS);
    const kept = await box.match(CLIENT_BUILD + clientId);
    return kept ? kept.text() : null;
  } catch (e) {
    return null;
  }
}

/** A build cache only once its whole precache is present. */
async function completeCache(version) {
  const name = buildCacheName(version);
  if (!(await caches.has(name))) return null;
  const cache = await caches.open(name);
  return (await cache.match(COMPLETE)) ? cache : null;
}

/** This build's offline page, or nothing when it is incomplete or another build. */
async function offlinePage() {
  const cache = await completeCache(VERSION);
  const cached = cache && (await cache.match('index.html'));
  if (!cached) return null;
  if (pageBuild(await cached.clone().text()) !== VERSION) return null;
  await writePageBuild(VERSION);
  return cached;
}

self.addEventListener('install', (event) => {
  event.waitUntil(
    (async () => {
      // From the server itself, never the browser's HTTP cache: a stale
      // copy would carry stale headers into the offline page. The marker
      // is written only after the whole precache, so a partial cache is
      // never a source for the page's files.
      const cache = await caches.open(CACHE);
      await cache.addAll(PRECACHE.map((url) => new Request(url, { cache: 'reload' })));
      // A cache with this name may have been written by an older shell.
      // Keep only what this build just fetched whole, so no file from
      // another build can survive under the completion marker.
      const precached = new Set(PRECACHE.map((url) => new URL(url, self.location.href).href));
      for (const request of await cache.keys()) {
        if (!precached.has(request.url)) await cache.delete(request);
      }
      await cache.put(COMPLETE, new Response('complete'));
      await self.skipWaiting();
    })(),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const keep = [CACHE, RENDERER, PAGE_BUILDS];
      let legacyOpenClient = false;
      try {
        // An open tab keeps its whole build until it closes or moves on:
        // dropping that cache under it would mix its lazy files with the
        // new build, the same failure this shell exists to prevent.
        const box = await caches.open(PAGE_BUILDS);
        const openClients = new Set(
          (await self.clients.matchAll({ type: 'window', includeUncontrolled: true })).map((client) => client.id),
        );
        let mappedOpenClient = false;
        for (const request of await box.keys()) {
          if (!request.url.startsWith(CLIENT_BUILD)) continue;
          const clientId = request.url.slice(CLIENT_BUILD.length);
          if (!openClients.has(clientId)) {
            await box.delete(request);
            continue;
          }
          const kept = await box.match(request);
          if (kept) {
            mappedOpenClient = true;
            keep.push(buildCacheName(await kept.text()));
          }
        }
        // Shells before this versioning work left no client map. While
        // such a client is still open, keep every cache rather than pull
        // the one its worker needs; the next navigation writes the map.
        legacyOpenClient = !mappedOpenClient && openClients.size > 0;
      } catch (e) {
        // Keeping the new build correct matters more than cleaning old ones.
      }
      for (const name of await caches.keys()) {
        if (name.startsWith('dutiva-wellness-') && !keep.includes(name) && !legacyOpenClient) {
          await caches.delete(name);
        }
      }
      // Open pages keep the worker that served them until they navigate:
      // claiming them here would move them onto a worker whose build they
      // may not be running.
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
            const html = await fresh.clone().text();
            const version = pageBuild(html);
            if (version) {
              await writeClientBuild(event.resultingClientId, version);
              await writePageBuild(version);
              if (version === VERSION) {
                const cache = await completeCache(VERSION);
                if (cache) await keepResponse(cache, 'index.html', fresh.clone());
              }
            }
          }
          return fresh;
        } catch (e) {
          const offline = await offlinePage();
          if (offline) await writeClientBuild(event.resultingClientId, VERSION);
          return offline || Response.error();
        }
      })(),
    );
    return;
  }

  event.respondWith(
    (async () => {
      const wanted = (await readClientBuild(event.clientId)) || (await readPageBuild()) || VERSION;
      const cache = await completeCache(wanted);
      if (isRenderer(url) && wanted === VERSION) {
        const renderer = await caches.open(RENDERER);
        const rendered = (await renderer.match(request)) || (cache && (await cache.match(request)));
        if (rendered) return rendered;
        const fresh = await fetch(request, { cache: 'no-store' });
        if (fresh.ok) await keepResponse(renderer, request, fresh.clone());
        return fresh;
      }
      // Only the cache for the page's own build, and only once complete:
      // a file from another build is worse than no cached file at all.
      if (cache) {
        const cached = await cache.match(request);
        if (cached) return cached;
      }
      const fresh = await fetch(request, { cache: 'no-store' });
      if (fresh.ok && cache) await keepResponse(cache, request, fresh.clone());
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
