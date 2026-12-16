/* ops-sweep — the scheduled passes (MODULES.md; ARCHITECTURE.md,
   Edge-function contract).

     run-all  pg_cron (0006), hourly: every pass across every open
              organization, authorized by the x-ops-sweep-secret header
              (OPS_SWEEP_SECRET, compared in constant time) and held under
              one lease (ops_acquire_lock, TTL 5 min) so an overlapping run
              skips instead of writing twice.

   One ops_sweep_runs row per run, written at its start (`running`) and
   finished with each pass's counts and warnings and the run's status
   (`ok`, `partial` when a pass warned or failed, `failed` when every pass
   failed) — so a 2xx that did nothing is visible as exactly that. The
   specs call for no member-scoped "run now": members see the sweep's work
   (tasks, statuses, notifications), never start it. */

import type { Deps } from '../_shared/deps.ts'
import { fail, json, readBody } from '../_shared/http.ts'
import { secretEquals } from '../_shared/secretEqual.ts'
import { processOpsErasureCleanups } from '../_shared/erasureCleanup.ts'
import { runPasses } from './sweep.ts'

export const LOCK_JOB = 'ops-sweep'
export const LOCK_TTL_SECONDS = 300

/** Hard outer transport bound for the cron envelope. Its legitimate body is
    only the fixed `run-all` action; this is an edge-memory ceiling, not an
    input policy. */
export const OPS_SWEEP_REQUEST_LIMIT = 64 * 1024

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok')
  const body = await readBody(req, OPS_SWEEP_REQUEST_LIMIT)
  if (body instanceof Response) return body
  if (body.action !== 'run-all') return fail('unknown_action', 400)
  const secret = deps.env('OPS_SWEEP_SECRET') ?? ''
  if (!secretEquals(req.headers.get('x-ops-sweep-secret') ?? '', secret)) {
    return fail('not_authorized', 401)
  }
  const instance = crypto.randomUUID()
  const { data: got, error: lockError } = await deps.admin.rpc('ops_acquire_lock', {
    p_job: LOCK_JOB,
    p_instance: instance,
    p_ttl_seconds: LOCK_TTL_SECONDS,
  })
  // No lease, no sweep: two overlapping runs must never both write.
  if (lockError) return fail('lock_unavailable', 503)
  if (got !== true) return json({ skipped: 'locked' })
  try {
    const started = deps.now().toISOString()
    const { data: run, error } = await deps.admin.from('ops_sweep_runs').insert({
      started_at: started,
      status: 'running',
      passes: {},
    }).select('id').single()
    if (error || !run) return fail('run_record_failed', 500)
    const runId = String((run as Record<string, unknown>).id)
    // Erasure receipts are time-sensitive privacy work. Finish exact-key
    // attachment cleanup the member-facing delete request could not.
    const erasure = await processOpsErasureCleanups(deps.admin).catch(() => ({
      pending: 0,
      finished: 0,
      failed: 1,
    }))
    const { status, passes } = await runPasses(deps, runId)
    const finished = deps.now().toISOString()
    const { error: fe } = await deps.admin.from('ops_sweep_runs').update({
      finished_at: finished < started ? started : finished,
      status,
      passes,
    }).eq('id', runId)
    if (fe) return fail('run_record_failed', 500, { run_id: runId })
    return json({ run_id: runId, status, passes, erasure })
  } finally {
    await deps.admin.rpc('ops_release_lock', { p_job: LOCK_JOB, p_instance: instance })
  }
}
