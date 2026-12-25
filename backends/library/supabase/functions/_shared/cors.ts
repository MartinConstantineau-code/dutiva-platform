/* Exact loopback development origins may be named in LIBRARY_WEB_ORIGINS,
   but loopback is never a production-default browser origin. */
export const CORS_FALLBACK_ORIGIN = 'https://library.dutiva.ca'

function allowed(origin: string): boolean {
  if (origin === '') return false
  if (origin === CORS_FALLBACK_ORIGIN) return true
  const extra = (Deno.env.get('LIBRARY_WEB_ORIGINS') ?? '').split(',').map((s) => s.trim())
  return extra.includes(origin)
}

export function withCors(req: Request, res: Response): Response {
  const origin = req.headers.get('Origin') ?? ''
  res.headers.set('Access-Control-Allow-Origin', allowed(origin) ? origin : CORS_FALLBACK_ORIGIN)
  res.headers.set('Access-Control-Allow-Methods', 'POST, OPTIONS')
  res.headers.set(
    'Access-Control-Allow-Headers',
    'authorization, x-client-info, apikey, content-type',
  )
  res.headers.set('Vary', 'Origin')
  return res
}
