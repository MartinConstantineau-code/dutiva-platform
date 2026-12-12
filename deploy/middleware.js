/*
 * The one project's routing middleware (ADR-0027), on Vercel's Node.js
 * runtime (the edge runtime is deprecated for it). It runs on every request,
 * before the filesystem, for what vercel.json cannot do there:
 *
 * 1. www.dutiva.ca -> dutiva.ca, with the site's HSTS (a host redirect in
 *    vercel.json answers with Vercel's default HSTS, without
 *    includeSubDomains).
 * 2. invest. and wellness.dutiva.ca: every path answered from this
 *    deployment (ADR-0027, amended 2026-11-28; they had projects of their
 *    own until then): `/app` from the Flutter app's build (`/_<app>/`),
 *    every other path from the product's React site (`/_<app>_site/`),
 *    its pages from its one `index.html`; Wellness's retired addresses
 *    redirect to `/app/` as its project did. A rewrite in vercel.json comes
 *    after the filesystem, so the site's own files would answer those
 *    hosts' `/`: the routing is here, before it. Their headers are
 *    vercel.json's (deploy/hosted/), by host.
 * 3. careers.dutiva.ca's /.well-known app-link files from its Flutter build
 *    (the rest of that host still routes as the app host always has).
 * 4. 404 for the private prefixes each app's build sits under (reached
 *    only through /app on the app's own host, by a rewrite that runs after
 *    this) and for directory indexes (Directory Listing is on for the
 *    project).
 *
 * The deploy writes TEST_HOSTS true for a preview only (`deploy_web.sh
 * --test-hosts`): the `x-dutiva-host` request header then stands for the
 * host, as vercel.json's host rules do in that build.
 */

const TEST_HOSTS = false

/** Keep in sync with vercel.json's Strict-Transport-Security. */
const HSTS = 'max-age=63072000; includeSubDomains'

/** The hosts this deployment answers whole, and the app each one is. */
const HOSTED = {
  'invest.dutiva.ca': 'invest',
  'wellness.dutiva.ca': 'wellness',
}

/** Wellness's retired addresses (its old project's redirects): its app now. */
const RETIRED = {
  wellness: /^\/(?:fr\/app(?:\/.*)?|community(?:\/(?:s|p)\/.+|\/notes(?:\/.*)?)?|fr\/communaute(?:\/(?:s|p)\/.+|\/notes(?:\/.*)?)?)$/,
}

const PRIVATE =
  /^\/_(?:hr|careers|press|ops|sentinel|library|web|wellness|invest|wellness_site|invest_site)(?:\/|$)/

/** A path that names a file (its last part has an extension). */
const FILE = /\/[^/]*\.[A-Za-z0-9]+$/

/** Folders with no index of their own: the file folders (any path in them
    without a file name) and the tools' parent. */
const DIRECTORY_INDEX = /^\/(?:(?:assets|brand|\.well-known)(?:\/[^.]*)?|tools|fr\/outils)\/?$/

export const config = {
  runtime: 'nodejs',
  matcher: '/:path*',
}

/** Where a hosted app's path is answered in this deployment. */
function hostedPath(app, path) {
  if (path === '/app' || path === '/app/') return `/_${app}`
  if (path.startsWith('/app/')) return FILE.test(path) ? `/_${app}${path.slice(4)}` : `/_${app}`
  if (FILE.test(path) || path.startsWith('/.well-known/')) return `/_${app}_site${path}`
  return `/_${app}_site`
}

function notFound() {
  return new Response('Not Found', {
    status: 404,
    headers: { 'content-type': 'text/plain; charset=utf-8', 'x-robots-tag': 'noindex' },
  })
}

export default function middleware(request) {
  const url = new URL(request.url)
  const host = (TEST_HOSTS && request.headers.get('x-dutiva-host')) || url.hostname

  if (host === 'www.dutiva.ca') {
    url.hostname = 'dutiva.ca'
    return new Response(null, {
      status: 308,
      headers: { Location: url.toString(), 'Strict-Transport-Security': HSTS },
    })
  }

  const app = HOSTED[host]
  if (app) {
    // The project's functions (Invest's sweep) answer as they are.
    if (url.pathname.startsWith('/api/')) return undefined
    if (RETIRED[app]?.test(url.pathname)) {
      return new Response(null, { status: 307, headers: { Location: '/app/' } })
    }
    const to = new URL(hostedPath(app, url.pathname) + url.search, url)
    return new Response(null, { headers: { 'x-middleware-rewrite': to.toString() } })
  }

  if (host === 'careers.dutiva.ca' && url.pathname.startsWith('/.well-known/')) {
    const to = new URL(`/_careers${url.pathname}` + url.search, url)
    return new Response(null, { headers: { 'x-middleware-rewrite': to.toString() } })
  }

  if (PRIVATE.test(url.pathname)) return notFound()
  if (DIRECTORY_INDEX.test(url.pathname)) return notFound()

  return undefined
}
