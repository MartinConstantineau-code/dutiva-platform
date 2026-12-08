/* The wire shape every Sentinel function answers in: JSON, a status, and on a
   refusal `{error: <code>}` the native client maps to its own {en, fr}
   copy. Server strings are never shown to a person. */

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8' },
  })
}

export function fail(code: string, status: number, extra: Record<string, unknown> = {}): Response {
  return json({ error: code, ...extra }, status)
}

export const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

export const isUuid = (v: unknown): v is string => typeof v === 'string' && UUID_RE.test(v)

/** A trimmed string capped at `max`, '' for anything else. */
export const clip = (v: unknown, max: number): string =>
  typeof v === 'string' ? v.trim().slice(0, max) : ''

/** A list of short strings, capped in count and length, blanks dropped. */
export const clipList = (v: unknown, count: number, max: number): string[] =>
  (Array.isArray(v) ? v : []).slice(0, count).map((s) => clip(s, max)).filter((s) => s !== '')

export type Lang = 'en' | 'fr'
export const langOf = (v: unknown): Lang => (v === 'fr' ? 'fr' : 'en')

/** The bearer token on a request, '' when absent. */
export function bearer(req: Request): string {
  const auth = req.headers.get('Authorization') ?? ''
  return auth.startsWith('Bearer ') ? auth.slice(7).trim() : ''
}
