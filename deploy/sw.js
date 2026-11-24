/*
 * The retired service workers' replacement (ADR-0027). dutiva.ca once ran
 * three: the React site's (/sw.js, scope /, caches dutiva-precache-*,
 * dutiva-runtime-*, dutiva-pages-*), HR's web app's (/app/sw.js, scope
 * /app/, caches dutiva-hr-*) and Careers' (/careers/portal/sw.js, scope
 * /careers/portal/). The browser's update check fetches each of those
 * addresses and gets this one: it takes over, clears every cache of this
 * origin (the site itself keeps none), unregisters, and reloads the open
 * pages so they come from the network: the new site, or the redirect to
 * an app's own host.
 *
 * The React pages dutiva.ca still serves register /sw.js; it then installs
 * and goes away again, and those pages keep working online.
 */
'use strict';

const DRAFTS = /^\/(?:fr\/)?(?:app|sign|careers|carrieres|workspace|demo)(?:\/|$)/;

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) await caches.delete(name);
      await self.registration.unregister();
      // Only the pages the old worker controlled (a fresh registration
      // controls none, so this never loops), and never one that may hold
      // a draft: an app, a half-signed document, an application, a
      // sign-in. Those go on their next visit, with no worker left.
      const pages = await self.clients.matchAll({ type: 'window' });
      for (const page of pages) {
        if (DRAFTS.test(new URL(page.url).pathname)) continue;
        page.navigate(page.url).catch(() => {});
      }
    })(),
  );
});
