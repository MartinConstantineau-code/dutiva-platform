/* sentinel-bot (ARCHITECTURE.md, Edge-function contract; dutiva-platform
   ADR-0024, step 5).

     run-all        pg_cron, authorized by x-sentinel-sweep-secret
                    (SENTINEL_SWEEP_SECRET, constant-time), under one lease
                    (sentinel_acquire_lock, 10 min): ingest, every
                    organization, the heartbeat, purges.
     run            a member's "Run the checks": a forced run of their
                    organization, rate-limited (sentinel_claim_run).
     verify-asset   a member's "Check now": the asset's open challenge looked
                    up (DNS TXT, or the file challenge from each address the
                    name resolves to); only this writes `verified` and the
                    address proofs.
     import-report  an nmap XML report the organization ran: open ports on
                    registered hosts fold into the same finding slots the
                    probe uses; unregistered hosts are counted, never added.
     delete-account the member's own account (not while they are the last
                    owner of an organization).

   Every answer is {…} or {error: code}. */

import { authenticate, type Member, requireMember } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { dedupeKey, evalPorts, scopeAssets, severityFor } from '../_shared/engine.ts'
import { fail, isUuid, json } from '../_shared/http.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { fetchChallenge, hostOf, isPublicAddress, liveNet, type Net } from '../_shared/probe.ts'
import { secretEquals } from '../_shared/secretEqual.ts'
import { parseNmap, verificationTxt } from '../_shared/sources.ts'
import { runAll, runOrg, type SweepCtx } from './sweep.ts'

type Row = Record<string, unknown>

/** Hard outer transport bound for one Sentinel engine/envelope request. The
    largest legitimate field is an nmap report whose existing product cap is
    five million UTF-16 code units; this leaves room for its worst UTF-8
    encoding plus ids and small routing fields. It is an edge-memory ceiling,
    not a report-size policy. */
export const SENTINEL_BOT_REQUEST_LIMIT = 16 * 1024 * 1024

const OPERATION_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const operationIdFrom = (value: unknown) => {
  const id = typeof value === 'string' ? value.trim() : ''
  return OPERATION_ID.test(id) ? id : null
}

type ErasureOperation = {
  operation_id: string
  erased_user_id: string
  status: 'account_deleted' | 'complete'
}

async function readErasureOperation(
  deps: Deps,
  operationId: string,
): Promise<ErasureOperation | null> {
  const { data, error } = await deps.admin
    .from('sentinel_erasure_operations')
    .select('operation_id,erased_user_id,status')
    .eq('operation_id', operationId)
    .maybeSingle()
  if (error) throw new Error(`erasure_operation_read:${error.message}`)
  return (data as ErasureOperation | null) ?? null
}

async function completeErasureOperation(
  deps: Deps,
  operation: ErasureOperation,
): Promise<Response> {
  if (operation.status !== 'complete') {
    const { error } = await deps.admin
      .from('sentinel_erasure_operations')
      .update({ status: 'complete', updated_at: new Date().toISOString() })
      .eq('operation_id', operation.operation_id)
    if (error) return fail('delete_failed', 500)
  }
  return json({ deleted: true, replayed: true })
}

export async function handle(
  req: Request,
  deps: Deps,
  net: Net = liveNet,
  now = () => new Date(),
): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204 })
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const read = await readJsonObjectAtMost(req, SENTINEL_BOT_REQUEST_LIMIT)
  if (read.kind === 'too_large') return fail('request_too_large', 413)
  if (read.kind === 'bad_json') return fail('bad_json', 400)
  const body = read.value
  const ctx: SweepCtx = { deps, net, now: now() }
  const action = String(body.action ?? '')

  if (action === 'run-all') {
    const secret = deps.env('SENTINEL_SWEEP_SECRET') ?? ''
    if (!secret || !secretEquals(req.headers.get('x-sentinel-sweep-secret') ?? '', secret)) {
      return fail('forbidden', 403)
    }
    const instance = crypto.randomUUID()
    const { data: got } = await deps.admin.rpc('sentinel_acquire_lock', {
      p_job: 'sweep',
      p_instance: instance,
      p_ttl_seconds: 600,
    })
    if (got !== true) return json({ skipped: 'locked' })
    try {
      return json(await runAll(ctx))
    } finally {
      await deps.admin.rpc('sentinel_release_lock', { p_job: 'sweep', p_instance: instance })
    }
  }

  let operationId: string | null = null
  if (action === 'delete-account' && body.operationId !== undefined) {
    operationId = operationIdFrom(body.operationId)
    if (operationId == null) return fail('invalid_operation_id', 400)
    const operation = await readErasureOperation(deps, operationId)
    if (operation) {
      const retrying = await authenticate(req, deps)
      if (!(retrying instanceof Response) && retrying.userId !== operation.erased_user_id) {
        return fail('forbidden', 403)
      }
      return await completeErasureOperation(deps, operation)
    }
  }

  const caller = await authenticate(req, deps)
  if (caller instanceof Response) return caller

  if (action === 'delete-account') return deleteAccount(deps, caller.userId, operationId)

  const orgId = body.organization_id ?? (await orgOfAsset(deps, body.asset_id))
  const member = await requireMember(caller, orgId)
  if (member instanceof Response) return member

  switch (action) {
    case 'run':
      return run(ctx, member)
    case 'verify-asset':
      return verify(ctx, member, body.asset_id)
    case 'import-report':
      return importReport(ctx, member, body)
    default:
      return fail('unknown_action', 400)
  }
}

async function orgOfAsset(deps: Deps, assetId: unknown): Promise<unknown> {
  if (!isUuid(assetId)) return undefined
  const { data } = await deps.admin.from('sentinel_assets').select('organization_id').eq(
    'id',
    assetId,
  ).maybeSingle()
  return (data as Row | null)?.organization_id
}

async function run(ctx: SweepCtx, m: Member): Promise<Response> {
  const { data: claim, error } = await ctx.deps.admin.rpc('sentinel_claim_run', {
    p_org: m.orgId,
    p_user: m.userId,
  })
  if (error) return fail('run_unavailable', 503)
  if ((claim as Row)?.allowed !== true) {
    return fail('rate_limited', 429, { scope: (claim as Row)?.scope })
  }
  const { data: org } = await ctx.deps.admin.from('organizations').select('id, scan_max_tier').eq(
    'id',
    m.orgId,
  ).single()
  const out = await runOrg(ctx, org as Row, { forced: true, trigger: 'manual' })
  return json({
    run_id: out.runId,
    checks: out.checksEvaluated,
    new: out.findingsNew,
    resolved: out.findingsResolved,
  })
}

async function verify(ctx: SweepCtx, m: Member, assetId: unknown): Promise<Response> {
  if (!isUuid(assetId)) return fail('not_found', 404)
  // Read through the member's own client: RLS says whether it is theirs.
  const { data: asset } = await m.db.from('sentinel_assets').select('*').eq('id', assetId)
    .maybeSingle()
  if (!asset) return fail('not_found', 404)
  const a = asset as Row
  const { data: open } = await ctx.deps.admin.from('sentinel_verifications').select('*')
    .eq('asset_id', a.id).is('verified_at', null).order('issued_at', { ascending: false }).limit(1)
  const v = ((open ?? []) as Row[])[0]
  if (!v) return fail('no_challenge', 400)
  const at = ctx.now.toISOString()
  if (Date.parse(String(v.expires_at)) <= ctx.now.getTime()) {
    await ctx.deps.admin.from('sentinel_verifications').update({
      last_result: 'expired',
      checked_at: at,
    }).eq('id', v.id)
    return json({ verified: false, result: 'expired', proven_addresses: [] })
  }
  let result: 'ok' | 'not_found' | 'mismatch' | 'unreachable' = 'not_found'
  const proven: string[] = []
  if (v.method === 'dns_txt') {
    try {
      const txt = await verificationTxt(ctx.deps.fetch, String(a.identifier))
      result = txt.some((t) => t.trim() === `sentinel-verification=${v.token}`)
        ? 'ok'
        : txt.some((t) => t.startsWith('sentinel-verification='))
        ? 'mismatch'
        : 'not_found'
    } catch {
      result = 'unreachable'
    }
  } else {
    const host = hostOf(a as { kind: string; identifier: string })
    const addresses = (await ctx.net.resolve(host)).filter(isPublicAddress)
    const outcomes: string[] = []
    for (const address of addresses) {
      const r = await fetchChallenge(ctx.net, address, host, String(v.token))
      if (r === 'ok') proven.push(address)
      outcomes.push(r)
    }
    result = proven.length ? 'ok' : outcomes.includes('mismatch') ? 'mismatch' : 'unreachable'
  }
  await ctx.deps.admin.from('sentinel_verifications').update({
    last_result: result,
    checked_at: at,
    verified_at: result === 'ok' ? at : null,
  }).eq('id', v.id)
  if (result !== 'ok') return json({ verified: false, result, proven_addresses: [] })
  await ctx.deps.admin.from('sentinel_assets').update({
    verification: 'verified',
    verification_method: v.method,
    verified_at: at,
  }).eq('id', a.id)
  const expires = new Date(ctx.now.getTime() + 30 * 86_400_000).toISOString()
  for (const address of proven) {
    await ctx.deps.admin.from('sentinel_address_proofs').delete().eq('asset_id', a.id).eq(
      'address',
      address,
    )
    await ctx.deps.admin.from('sentinel_address_proofs').insert({
      organization_id: a.organization_id,
      asset_id: a.id,
      address,
      proven_at: at,
      expires_at: expires,
      verification_id: v.id,
    })
  }
  return json({ verified: true, result: null, proven_addresses: proven })
}

async function importReport(ctx: SweepCtx, m: Member, body: Row): Promise<Response> {
  const content = typeof body.content === 'string' ? body.content : ''
  if (!content.trim()) return fail('empty_file', 400)
  if (content.length > 5 * 1024 * 1024) return fail('file_too_large', 413)
  const fileName = String(body.file_name ?? '').slice(0, 300)
  const parsed = parseNmap(content)
  const record = async (status: 'ok' | 'failed', report: Row) => {
    const { data } = await ctx.deps.admin.from('sentinel_imports').insert({
      organization_id: m.orgId,
      format: 'nmap_xml',
      file_name: fileName,
      status,
      report,
      imported_by: m.userId,
    }).select('id').single()
    return ((data ?? {}) as Row).id
  }
  if (parsed.hosts.length === 0 && parsed.errors.length) {
    const id = await record('failed', { hosts: 0, ports: 0, findings: 0, errors: parsed.errors })
    return json({ import_id: id, status: 'failed', errors: parsed.errors })
  }
  const { data: assets } = await ctx.deps.admin.from('sentinel_assets').select('*').eq(
    'organization_id',
    m.orgId,
  )
  const { data: checks } = await ctx.deps.admin.from('sentinel_checks').select('*').eq(
    'organization_id',
    m.orgId,
  )
  const { data: found } = await ctx.deps.admin.from('sentinel_findings').select('*').eq(
    'organization_id',
    m.orgId,
  )
  const byKey = new Map(((found ?? []) as Row[]).map((f) => [String(f.dedupe_key), f]))
  let ports = 0, findings = 0, unmatched = 0
  const now = ctx.now.toISOString()
  for (const h of parsed.hosts) {
    ports += h.ports.length
    const asset = ((assets ?? []) as Row[]).find((a) =>
      a.kind === 'host' && !a.archived_at &&
      (a.identifier === h.address || h.hostnames.includes(String(a.identifier)))
    )
    if (!asset) {
      unmatched++
      continue
    }
    const allowed = ((checks ?? []) as Row[])
      .filter((c) =>
        c.kind === 'port_surface' &&
        scopeAssets((c.scope ?? {}) as never, [asset] as never[]).length
      )
      .flatMap((c) => ((c.params as Row)?.allowedPorts ?? []) as number[])
    for (
      const miss of evalPorts(h.ports.map((p) => ({ port: p.port, banner: p.service })), allowed)
    ) {
      // The probe's slot: an imported port and a probed one never double-file.
      const key = dedupeKey('port_surface', String(asset.id), miss.signature)
      const severity = severityFor({
        base: miss.base,
        criticality: String(asset.criticality ?? 'standard'),
      })
      const detail = {
        observed: miss.observed,
        expected: miss.expected,
        lineEn: miss.lineEn,
        lineFr: miss.lineFr,
        source: 'import',
      }
      const prior = byKey.get(key)
      if (prior) {
        await ctx.deps.admin.from('sentinel_findings').update({
          last_seen_at: now,
          eval_detail: detail,
          ...(prior.status === 'resolved'
            ? { status: 'reopened', first_seen_at: now, resolved_at: null }
            : {}),
        }).eq('id', prior.id)
      } else {
        await ctx.deps.admin.from('sentinel_findings').insert({
          organization_id: m.orgId,
          asset_id: asset.id,
          kind: 'port_surface',
          severity,
          status: 'new',
          signature: miss.signature,
          dedupe_key: key,
          eval_detail: detail,
          title_en: miss.titleEn,
          title_fr: miss.titleFr,
          first_seen_at: now,
          last_seen_at: now,
        })
      }
      findings++
    }
  }
  const id = await record('ok', {
    hosts: parsed.hosts.length,
    ports,
    findings,
    unmatched,
    errors: parsed.errors,
  })
  return json({
    import_id: id,
    status: 'ok',
    hosts: parsed.hosts.length,
    ports,
    findings,
    unmatched,
  })
}

async function deleteAccount(
  deps: Deps,
  userId: string,
  operationId: string | null,
): Promise<Response> {
  const { data: mine } = await deps.admin.from('organization_members').select(
    'organization_id, role',
  ).eq('user_id', userId)
  for (const m of ((mine ?? []) as Row[]).filter((m) => m.role === 'owner')) {
    const { data: owners } = await deps.admin.from('organization_members').select('user_id')
      .eq('organization_id', m.organization_id).eq('role', 'owner')
    if (((owners ?? []) as Row[]).length <= 1) return fail('last_owner', 409)
  }
  const { data, error } = await deps.admin.rpc('sentinel_delete_account', {
    p_user: userId,
    p_operation_id: operationId,
  })
  if (error) return fail('delete_failed', 500)
  const code = (data as Row | null)?.error
  if (code === 'not_found' && operationId != null) {
    const operation = await readErasureOperation(deps, operationId)
    if (operation) return await completeErasureOperation(deps, operation)
  }
  if (code) return fail(String(code), code === 'last_owner' ? 409 : 404)
  if (operationId != null) {
    const { error: operationError } = await deps.admin
      .from('sentinel_erasure_operations')
      .update({ status: 'complete', updated_at: new Date().toISOString() })
      .eq('operation_id', operationId)
    if (operationError) return fail('delete_failed', 500)
  }
  return json({ deleted: true })
}
