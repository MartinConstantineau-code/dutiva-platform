/**
 * /api/cron/sweep — Vercel cron 07:45 UTC. Vercel sends
 * `Authorization: Bearer $CRON_SECRET`; the route accepts CRON_SECRET and
 * falls back to INVEST_SWEEP_SECRET when CRON_SECRET is unset. It
 * dispatches invest-bot `run-all` with the service key plus the edge
 * function's own INVEST_SWEEP_SECRET, and returns 202 — it never awaits
 * the sweep (which can outlast a serverless duration budget).
 */
export const config = { runtime: "edge" };

interface EdgeCtx {
  waitUntil?: (p: Promise<unknown>) => void;
}

/* Constant-time compare: both sides hash to fixed-length digests, so
   neither the secret's length nor the first differing byte shows in the
   response timing. */
async function secretMatches(given: string, expected: string): Promise<boolean> {
  const enc = new TextEncoder();
  const [a, b] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(given)),
    crypto.subtle.digest("SHA-256", enc.encode(expected)),
  ]);
  const x = new Uint8Array(a);
  const y = new Uint8Array(b);
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x[i] ^ y[i];
  return diff === 0;
}

export default async function handler(req: Request, ctx?: EdgeCtx): Promise<Response> {
  if (req.method !== "GET" && req.method !== "POST") {
    return new Response("method not allowed", { status: 405 });
  }
  const sweepSecret = process.env.INVEST_SWEEP_SECRET;
  const cronSecret = process.env.CRON_SECRET || sweepSecret;
  const auth = req.headers.get("authorization") ?? "";
  if (!cronSecret || !(await secretMatches(auth, `Bearer ${cronSecret}`))) {
    return new Response("unauthorized", { status: 401 });
  }
  const supabaseUrl = process.env.SUPABASE_URL;
  const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  // The edge function checks its own secret — without it run-all 401s.
  if (!supabaseUrl || !serviceKey || !sweepSecret) {
    return new Response("misconfigured", { status: 500 });
  }
  /* Dispatch and answer 202 without blocking on the sweep — but a bare
     `void fetch` can freeze before the request is even transmitted, so the
     dispatch rides waitUntil where the runtime offers it and otherwise is
     awaited far enough to confirm acceptance. The upstream function then
     runs the sweep to completion; smoke asserts the rows it writes. */
  const dispatch = fetch(`${supabaseUrl}/functions/v1/invest-bot`, {
    method: "POST",
    redirect: "error",
    headers: {
      "content-type": "application/json",
      authorization: `Bearer ${serviceKey}`,
      apikey: serviceKey,
      "x-invest-sweep": sweepSecret,
    },
    body: JSON.stringify({ action: "run-all" }),
    // Dispatch acceptance is quick; a stalled route is a failed dispatch,
    // not a reason to consume the cron invocation indefinitely.
    signal: AbortSignal.timeout(15_000),
  })
    .then((r) => r.status)
    .catch(() => null);
  if (ctx?.waitUntil) {
    ctx.waitUntil(dispatch);
    return new Response(JSON.stringify({ dispatched: true }), {
      status: 202,
      headers: { "content-type": "application/json" },
    });
  }
  const status = await dispatch;
  if (status === null || status >= 500) {
    return new Response(JSON.stringify({ dispatched: false }), {
      status: 502,
      headers: { "content-type": "application/json" },
    });
  }
  return new Response(JSON.stringify({ dispatched: true }), {
    status: 202,
    headers: { "content-type": "application/json" },
  });
}
