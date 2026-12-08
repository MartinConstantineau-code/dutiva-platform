/* CORS for Sentinel's web app (ADR-0008: the installable web app at parity).
   The native apps send no Origin and need none of this; a browser request
   from an unlisted origin gets the production origin back, so its preflight
   fails and the call is never sent. Ported from the portal's
   `_shared/cors.ts`, with Sentinel's own origins (more through
   SENTINEL_WEB_ORIGINS, comma-separated). */

export const CORS_FALLBACK_ORIGIN = 'https://sentinel.dutiva.ca'

const ORIGIN_PATTERNS = [
  /^http:\/\/localhost(?::\d+)?$/,
  /^http:\/\/127\.0\.0\.1(?::\d+)?$/,
]

function allowed(origin: string): boolean {
  if (origin === '') return false
  if (origin === CORS_FALLBACK_ORIGIN) return true
  const extra = (Deno.env.get('SENTINEL_WEB_ORIGINS') ?? '').split(',').map((s) => s.trim())
  return extra.includes(origin) || ORIGIN_PATTERNS.some((p) => p.test(origin))
}

export function corsOrigin(req?: Request): string {
  const origin = req?.headers.get('Origin') ?? ''
  return allowed(origin) ? origin : CORS_FALLBACK_ORIGIN
}

const ALLOW_HEADERS = 'authorization, x-client-info, apikey, content-type, x-sentinel-sweep-secret'

export function corsHeaders(req?: Request): Record<string, string> {
  return {
    'Access-Control-Allow-Origin': corsOrigin(req),
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': ALLOW_HEADERS,
    Vary: 'Origin',
  }
}

/** Stamps the CORS headers on a built Response and returns it. */
export function withCors(req: Request, res: Response): Response {
  for (const [name, value] of Object.entries(corsHeaders(req))) res.headers.set(name, value)
  return res
}
