/* sentinel-probe — internal only (ARCHITECTURE.md, Edge-function contract):
   no client reaches it. The sweep and Vigil's accepted `request_probe` run
   the same gate and the same audit in-process (`_shared/probe.ts`); this
   entry exists for an operator's smoke test, behind the sweep secret, and
   answers what the gate would decide for an asset now, writing the refusal
   or the run to the probe log like any other attempt. */

import { withCors } from '../_shared/cors.ts'
import { liveDeps } from '../_shared/deps.ts'
import { checkTier } from '../_shared/engine.ts'
import { fail, isUuid, json } from '../_shared/http.ts'
import { gate, type GateAsset, type Proof } from '../_shared/probe.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { finishProbe, reserveProbe } from '../_shared/probeAudit.ts'
import { secretEquals } from '../_shared/secretEqual.ts'

/* Hard outer transport bound for the operator smoke envelope. Legitimate
   bodies are one asset id and check kind; this is an edge-memory ceiling,
   not input policy. */
export const SENTINEL_PROBE_REQUEST_LIMIT = 64 * 1024

Deno.serve(async (req) => {
  const deps = liveDeps()
  if (!deps) return withCors(req, fail('server_misconfigured', 500))
  const secret = deps.env('SENTINEL_SWEEP_SECRET') ?? ''
  if (!secret || !secretEquals(req.headers.get('x-sentinel-sweep-secret') ?? '', secret)) {
    return withCors(req, fail('forbidden', 403))
  }
  const read = await readJsonObjectAtMost(req, SENTINEL_PROBE_REQUEST_LIMIT)
  if (read.kind === 'too_large') return withCors(req, fail('request_too_large', 413))
  if (read.kind === 'bad_json') return withCors(req, fail('bad_request', 400))
  const body = read.value
  if (
    !isUuid(body.asset_id) ||
    (body.check_kind !== 'http_surface' && body.check_kind !== 'port_surface')
  ) {
    return withCors(req, fail('bad_request', 400))
  }
  const { data: asset } = await deps.admin.from('sentinel_assets').select('*').eq(
    'id',
    body.asset_id,
  ).maybeSingle()
  if (!asset) return withCors(req, fail('not_found', 404))
  const a = asset as Record<string, unknown>
  const { data: org } = await deps.admin.from('organizations').select('scan_max_tier').eq(
    'id',
    a.organization_id,
  ).single()
  const { data: proofs } = await deps.admin.from('sentinel_address_proofs').select('*').eq(
    'asset_id',
    a.id,
  )
  const tier = checkTier(String(body.check_kind))
  const reservation = await reserveProbe(deps.admin, {
    organization_id: a.organization_id,
    asset_id: a.id,
    tier,
    target: a.identifier,
    actor: 'sweep',
  })
  if ('error' in reservation) return withCors(req, fail('write_failed', 500))
  const reason = gate({
    asset: a as unknown as GateAsset,
    ceiling: Number((org as Record<string, unknown>)?.scan_max_tier ?? 0),
    tier,
    proofs: (proofs ?? []) as unknown as Proof[],
    budget: reservation.reservation.budget,
    now: new Date(),
  })
  await finishProbe(deps.admin, reservation.reservation.id, {
    status: reason ? 'refused' : 'failed',
    reason,
    detail: { smoke: true, contacted: false },
    duration_ms: 0,
  })
  return withCors(req, json({ allowed: reason === null, reason }))
})
