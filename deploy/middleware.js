/*
 * The one project's routing middleware (ADR-0027), on Vercel's Node.js
 * runtime (the edge runtime is deprecated for it). It runs on every request,
 * before the filesystem, for what vercel.json cannot do there:
 *
 * 1. www.dutiva.ca -> dutiva.ca, with the site's HSTS (a host redirect in
 *    vercel.json answers with Vercel's default HSTS, without
 *    includeSubDomains).
 * 2. invest. and wellness.dutiva.ca: /app is the isolated Flutter app.
 *    Known public landing/pricing paths redirect to the platform's static
 *    site; absent legacy paths fail closed until explicitly replaced.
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

/** The maintained static public destinations (no external repository). */
const PUBLIC = {
  invest: { '/': '/novera', '/fr': '/fr/novera', '/pricing': '/novera/pricing', '/fr/tarifs': '/fr/novera/tarifs' },
  wellness: { '/': '/wellness', '/fr': '/fr/mieux-etre', '/pricing': '/wellness/pricing', '/fr/tarifs': '/fr/mieux-etre/tarifs' },
}

function hostedPath(app, path) {
  if (path === '/app' || path === '/app/') return `/_${app}`
  if (path.startsWith('/app/')) return FILE.test(path) ? `/_${app}${path.slice(4)}` : `/_${app}`
  return null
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
    const path = hostedPath(app, url.pathname)
    if (path === null) {
      const publicPath = PUBLIC[app][url.pathname.replace(/\/$/, '') || '/']
      if (!publicPath) return notFound()
      return new Response(null, { status: 307, headers: { Location: `https://dutiva.ca${publicPath}` } })
    }
    const to = new URL(path + url.search, url)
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
