/* The wire shape every Ops function answers in: JSON, a status, and on a
   refusal `{error: <code>}` the native core maps to its own {en, fr} words.
   Server strings are never shown to a person as an error. (Press's.) */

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

export type Lang = 'en' | 'fr'
export const langOf = (v: unknown): Lang => (v === 'fr' ? 'fr' : 'en')

/** The bearer token on a request, '' when absent. */
export function bearer(req: Request): string {
  const auth = req.headers.get('Authorization') ?? ''
  return auth.startsWith('Bearer ') ? auth.slice(7).trim() : ''
}

export type Body = Record<string, unknown>

/** The JSON object a POST carries, or a 400/405 to send back. */
export async function readBody(req: Request): Promise<Body | Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  try {
    const parsed = await req.json()
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return fail('bad_json', 400)
    return parsed as Body
  } catch {
    return fail('bad_json', 400)
  }
}

/** The code a PostgREST error carries: a guard's own (SQLSTATE P0001, the
    message the code, DATA_MODEL.md Refusals), else a family name. */
export function dbErrorCode(error: unknown): string {
  const e = (error ?? {}) as { code?: string; message?: string }
  if (e.code === 'P0001' && e.message) return e.message
  switch (e.code) {
    case '42501':
      return 'not_allowed'
    case '23505':
      return 'duplicate'
    case '23503':
      return 'not_found'
    case '23514':
      return 'invalid'
    default:
      return 'write_failed'
  }
}
