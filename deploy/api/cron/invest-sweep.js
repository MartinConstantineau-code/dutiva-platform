/*
 * /api/cron/invest-sweep: Invest's daily sweep, this project's cron at
 * 07:45 UTC (deploy/vercel.dart). It was Invest's own project's
 * `/api/cron/sweep` until 2026-11-28 (ADR-0027, amended then).
 *
 * Vercel calls it with `Authorization: Bearer $CRON_SECRET`; anything else
 * is refused. It asks Invest's `invest-bot` edge function for `run-all`
 * with the sweep secret (`x-invest-sweep`), the only credential that call
 * takes: the function reads every book with its own service key. The
 * public key passes Supabase's gateway; no service key lives here. It
 * answers 202 without waiting for the sweep, which can outlast a
 * function's time.
 *
 * Its settings, this project's (Invest's names, beside HR's own):
 * CRON_SECRET, INVEST_SWEEP_SECRET (the same as invest-bot's),
 * INVEST_SUPABASE_URL, and INVEST_SUPABASE_ANON_KEY (the public key in its
 * JWT form, which the gateway checks).
 */
export const config = { runtime: 'edge' }

/* Constant time: both sides hashed to fixed-length digests, so neither the
   secret's length nor its first differing byte shows in the timing. */
async function secretMatches(given, expected) {
  const enc = new TextEncoder()
  const [a, b] = await Promise.all([
    crypto.subtle.digest('SHA-256', enc.encode(given)),
    crypto.subtle.digest('SHA-256', enc.encode(expected)),
  ])
  const x = new Uint8Array(a)
  const y = new Uint8Array(b)
  let diff = 0
  for (let i = 0; i < x.length; i++) diff |= x[i] ^ y[i]
  return diff === 0
}

function answer(body, status) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json', 'x-robots-tag': 'noindex' },
  })
}

export default async function handler(req, ctx) {
  if (req.method !== 'GET' && req.method !== 'POST') return answer({ error: 'method' }, 405)
  const cronSecret = process.env.CRON_SECRET
  const auth = req.headers.get('authorization') ?? ''
  if (!cronSecret || !(await secretMatches(auth, `Bearer ${cronSecret}`))) {
    return answer({ error: 'unauthorized' }, 401)
  }
  const url = process.env.INVEST_SUPABASE_URL
  const key = process.env.INVEST_SUPABASE_ANON_KEY
  const sweepSecret = process.env.INVEST_SWEEP_SECRET
  if (!url || !key || !sweepSecret) return answer({ error: 'misconfigured' }, 500)
  /* Dispatched, not awaited to the end: a bare fetch can freeze before it
     is even sent, so it rides waitUntil where the runtime offers it, and is
     otherwise awaited far enough to see it accepted. */
  const dispatch = fetch(`${url}/functions/v1/invest-bot`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: `Bearer ${key}`,
      apikey: key,
      'x-invest-sweep': sweepSecret,
    },
    body: JSON.stringify({ action: 'run-all' }),
  })
    .then((r) => r.status)
    .catch(() => null)
  if (ctx?.waitUntil) {
    ctx.waitUntil(dispatch)
    return answer({ dispatched: true }, 202)
  }
  const status = await dispatch
  if (status === null || status >= 500) return answer({ dispatched: false }, 502)
  return answer({ dispatched: true }, 202)
}
