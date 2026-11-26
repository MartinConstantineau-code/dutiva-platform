/*
 * The one project's routing middleware (ADR-0027), on Vercel's Node.js
 * runtime (the edge runtime is deprecated for it). It runs on every request,
 * before the filesystem, for what vercel.json cannot do there:
 *
 * 1. www.dutiva.ca -> dutiva.ca, with the site's HSTS (a host redirect in
 *    vercel.json answers with Vercel's default HSTS, without
 *    includeSubDomains).
 * 2. invest. and wellness.dutiva.ca: every path proxied to their old
 *    projects, unchanged (landing, invite request, staff console, privacy,
 *    /app). A rewrite in vercel.json comes after the filesystem, so the
 *    site's own files would answer those hosts' `/`.
 * 3. 404 for the private prefixes each app's build sits under (reached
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

const PROXIED = {
  'invest.dutiva.ca': 'https://invest-swart-sigma.vercel.app',
  'wellness.dutiva.ca': 'https://dutiva-wellness.vercel.app',
}

const PRIVATE = /^\/_(?:hr|careers|press|ops|sentinel|library|web)(?:\/|$)/

/** Folders with no index of their own: the file folders (any path in them
    without a file name) and the tools' parent. */
const DIRECTORY_INDEX = /^\/(?:(?:assets|brand|\.well-known)(?:\/[^.]*)?|tools|fr\/outils)\/?$/

export const config = {
  runtime: 'nodejs',
  matcher: '/:path*',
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

  const origin = PROXIED[host]
  if (origin) {
    return new Response(null, {
      headers: { 'x-middleware-rewrite': origin + url.pathname + url.search },
    })
  }

  if (PRIVATE.test(url.pathname)) return notFound()
  if (DIRECTORY_INDEX.test(url.pathname)) return notFound()

  return undefined
}
