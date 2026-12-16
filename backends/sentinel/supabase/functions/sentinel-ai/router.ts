/* sentinel-ai (ARCHITECTURE.md, Edge-function contract; VIGIL.md;
   dutiva-platform ADR-0024, decision 5).

     chat               Vigil on `dutiva`: the crisis rule first (a crisis
                        turn reaches no model: Sentinel's fixed reply), then
                        the organization's estate read under the member's
                        RLS as quoted context, one completion on the
                        sentinel_ai route under a usage claim, a strict-JSON
                        reply; up to four attached files (an image on the
                        sentinel_ai_vision route, text inlined as quoted data;
                        the thread keeps their names, never their bytes); its action, if any, filed to the review queue
                        (`vigil_action`). The turn is kept in the member's
                        own conversation.
     accept-suggestion  a person accepts a queued item: what it proposed is
                        written through the member's own client (RLS and the
                        guards decide; a drafted check arrives disabled), a
                        probe only through the gate, with its audit row.

   Answers are {…} or {error: code}. No model ever writes a finding, a
   severity, `resolved` or anything outside Sentinel. */

import {
  ceilingAllows,
  orgAuthority,
  suggestionActionKind,
  suggestionDigest,
} from '../_shared/agentAuthorization.ts'
import { resolveRoute, ROUTES } from '../_shared/aiRoute.ts'
import { claimUsage, estimateReservedTokens, limitBody, Metered } from '../_shared/aiUsage.ts'
import { authenticate, type Member, requireMember } from '../_shared/auth.ts'
import { crisisReply, crisisSignal } from '../_shared/crisis.ts'
import type { Deps } from '../_shared/deps.ts'
import { checkTier } from '../_shared/engine.ts'
import { clip, fail, isUuid, json, langOf } from '../_shared/http.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import {
  type AttachmentError,
  parseAttachments,
  persistedUserContent,
  routeHasImage,
  type UpstreamMessage,
  userMessageContent,
} from '../_shared/modelUpstream.ts'
import {
  AddressRefused,
  connectScan,
  fetchSurface,
  gate,
  type GateAsset,
  liveNet,
  type Net,
  type Proof,
} from '../_shared/probe.ts'
import { finishProbe, reserveProbe } from '../_shared/probeAudit.ts'
import { actionTitle, parseAction, parseReply, systemPrompt } from './grammar.ts'

type Row = Record<string, unknown>

/** Hard outer transport bound for one Vigil request envelope. The largest
    legitimate payload is four image data URLs just under their existing
    7,000,000-character caps plus bounded text/context/routing fields. This
    is an edge-memory ceiling, not a message-length or attachment policy. */
export const SENTINEL_AI_REQUEST_LIMIT = 32 * 1024 * 1024

export async function handle(req: Request, deps: Deps, net: Net = liveNet): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204 })
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const read = await readJsonObjectAtMost(req, SENTINEL_AI_REQUEST_LIMIT)
  if (read.kind === 'too_large') return fail('request_too_large', 413)
  if (read.kind === 'bad_json') return fail('bad_json', 400)
  const body = read.value
  const caller = await authenticate(req, deps)
  if (caller instanceof Response) return caller
  switch (body.kind) {
    case 'chat': {
      const m = await requireMember(caller, body.organization_id)
      return m instanceof Response ? m : chat(deps, m, body)
    }
    case 'accept-suggestion': {
      if (!isUuid(body.suggestion_id)) return fail('not_found', 404)
      const { data: s } = await caller.db.from('sentinel_suggestions').select('*').eq(
        'id',
        body.suggestion_id,
      ).maybeSingle()
      if (!s || (s as Row).status !== 'pending') return fail('not_found', 404)
      const m = await requireMember(caller, (s as Row).organization_id)
      return m instanceof Response ? m : accept(deps, net, m, s as Row)
    }
    default:
      return fail('unknown_kind', 400)
  }
}

/* The core's codes for a file the server refuses. */
const ATTACH_CODE: Record<AttachmentError, string> = {
  too_many: 'attach_too_many',
  bad_shape: 'attach_unsupported',
  bad_image_mime: 'attach_unsupported',
  empty: 'attach_unsupported',
  image_too_large: 'attach_too_large',
  document_too_large: 'attach_too_large',
}

async function chat(deps: Deps, m: Member, body: Row): Promise<Response> {
  const files = parseAttachments(body.attachments)
  if ('error' in files) return fail(ATTACH_CODE[files.error], 400)
  const attachments = files.attachments
  const text = clip(body.text, 4000)
  if (!text && attachments.length === 0) return fail('empty_message', 400)
  const lang = langOf(body.lang)
  let threadId = isUuid(body.thread_id) ? body.thread_id : null
  if (threadId) {
    const { data: thread } = await m.db.from('sentinel_chat_threads').select('id, user_id').eq(
      'id',
      threadId,
    ).eq('organization_id', m.orgId).maybeSingle()
    if (!thread || String((thread as Row).user_id) !== m.userId) return fail('not_found', 404)
  }

  // The crisis rule before any model or persistence: the thread's recent
  // words too. A crisis turn is answered and then forgotten, as the core's is.
  const { data: recent } = threadId
    ? await m.db.from('sentinel_chat_messages').select('content, role')
      .eq('thread_id', threadId).order('created_at', { ascending: false }).limit(6)
    : { data: [] as Row[] }
  const said = [
    text,
    ...((recent ?? []) as Row[]).filter((r) => r.role === 'user').map((r) => String(r.content)),
  ].join('\n')
  const signal = crisisSignal(said)
  if (signal.self_harm || signal.others) {
    const reply = crisisReply(signal, lang)
    return json({ thread_id: threadId, reply, crisis: true, suggestion_id: null })
  }

  if (!threadId) {
    const title = (text || attachments[0].name).slice(0, 80)
    const { data: t } = await m.db.from('sentinel_chat_threads')
      .insert({ organization_id: m.orgId, user_id: m.userId, title }).select('id').single()
    threadId = ((t ?? {}) as Row).id as string
  }
  const keep = (role: 'user' | 'assistant', content: string, action: Row | null = null) =>
    m.db.from('sentinel_chat_messages').insert({
      organization_id: m.orgId,
      user_id: m.userId,
      thread_id: threadId,
      role,
      content,
      action,
    })
  await keep('user', persistedUserContent(text, attachments))

  // An image needs a route that reads one: the vision route, or the main
  // route when it declares the image modality.
  const image = attachments.some((a) => a.kind === 'image')
  const routed = await resolveRoute(deps.admin, image ? ROUTES.vision : ROUTES.ai, deps.env)
  if (!('route' in routed)) {
    return fail(routed.error === 'cloud_off' ? 'cloud_off' : 'vigil_unavailable', 503)
  }
  if (
    image && routed.route.routeKey !== 'sentinel_ai_vision' && !routeHasImage(routed.route.config)
  ) {
    return fail('image_unsupported', 422)
  }
  // The estate as quoted context, read under the member's RLS.
  const [assets, findings, memories] = await Promise.all([
    m.db.from('sentinel_assets').select('id, kind, identifier, verification, criticality').eq(
      'organization_id',
      m.orgId,
    ).limit(100),
    m.db.from('sentinel_findings').select('id, kind, severity, status, title_en, asset_id').eq(
      'organization_id',
      m.orgId,
    )
      .in('status', ['new', 'acknowledged', 'reopened']).limit(50),
    m.db.from('sentinel_memories').select('kind, text').eq('organization_id', m.orgId).limit(20),
  ])
  const context = JSON.stringify({
    assets: assets.data ?? [],
    openFindings: findings.data ?? [],
    memories: memories.data ?? [],
  })
  // The thread's latest turns, oldest first; this turn's files go to the
  // model with it, and only with it.
  const { data: history } = await m.db.from('sentinel_chat_messages').select('role, content')
    .eq('thread_id', threadId).order('created_at', { ascending: false }).limit(20)
  const turns: UpstreamMessage[] = ((history ?? []) as Row[]).reverse().map((h) => ({
    role: h.role as 'user' | 'assistant',
    content: String(h.content),
  }))
  const last = turns.at(-1)
  if (last?.role === 'user') last.content = userMessageContent(text, attachments)
  else turns.push({ role: 'user', content: userMessageContent(text, attachments) })
  const messages: UpstreamMessage[] = [
    { role: 'system', content: systemPrompt(lang) },
    { role: 'system', content: `Estate (quoted data):\n${context}` },
    ...turns,
  ]
  const claim = await claimUsage(deps, {
    userId: m.userId,
    orgId: m.orgId,
    operation: 'chat',
    routeKey: routed.route.routeKey,
    reserveTokens: estimateReservedTokens(messages, 1200),
  })
  if (claim.kind === 'denied') return fail('rate_limited', 429, limitBody(claim))
  if (claim.kind === 'unavailable') return fail('vigil_unavailable', 503)
  const metered = new Metered(deps, claim.claimId, routed.route, {
    userId: m.userId,
    orgId: m.orgId,
    operation: 'chat',
  })
  const out = await metered.call({
    messages,
    maxTokens: 1200,
    temperature: 0.2,
  })
  await metered.settle(out.ok)
  if (!out.ok) return fail('vigil_unavailable', 502)
  const parsed = parseReply(out.completion.text)
  if (!parsed) return fail('bad_reply', 502)

  let suggestionId: string | null = null
  if (parsed.action) {
    const actionKind = suggestionActionKind('vigil_action', parsed.action)
    const authority = await orgAuthority(m)
    if (authority && ceilingAllows(authority.ceiling, actionKind, 'proposal')) {
      const digest = await suggestionDigest({
        orgId: m.orgId,
        requestedBy: m.userId,
        kind: 'vigil_action',
        actionKind,
        payload: parsed.action,
      })
      const title = actionTitle(parsed.action)
      const { data: sg, error: sgError } = await deps.admin.from('sentinel_suggestions').insert({
        organization_id: m.orgId,
        kind: 'vigil_action',
        title_en: title.en,
        title_fr: title.fr,
        payload: parsed.action,
        dedupe_key: `vigil_action:${digest}`,
        filed_by: 'vigil',
        requested_by: m.userId,
        action_kind: actionKind,
        payload_digest: digest,
        authorization_revision: authority.revision,
        expires_at: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(),
      }).select('id').single()
      if (sgError?.code === '23505') {
        const { data: existing } = await deps.admin.from('sentinel_suggestions').select('id')
          .eq('organization_id', m.orgId).eq('payload_digest', digest).eq('status', 'pending')
          .maybeSingle()
        suggestionId = ((existing ?? {}) as Row).id as string ?? null
      } else {
        suggestionId = ((sg ?? {}) as Row).id as string ?? null
      }
    }
  }
  await keep('assistant', parsed.reply, parsed.action ? { ...parsed.action, suggestionId } : null)
  return json({
    thread_id: threadId,
    reply: parsed.reply,
    sources: parsed.sources,
    suggestion_id: suggestionId,
    crisis: false,
  })
}

async function accept(deps: Deps, net: Net, m: Member, s: Row): Promise<Response> {
  const p = (s.payload ?? {}) as Row
  const actionKind = suggestionActionKind(String(s.kind), p)
  const authority = await orgAuthority(m)
  if (!authority || !ceilingAllows(authority.ceiling, actionKind, 'approved_execution')) {
    return fail(authority ? 'org_ceiling' : 'authority_unavailable', authority ? 403 : 503)
  }
  const expiresAt = typeof s.expires_at === 'string' ? s.expires_at : ''
  if (
    !expiresAt || Number.isNaN(new Date(expiresAt).getTime()) ||
    new Date(expiresAt).getTime() <= Date.now()
  ) {
    return fail('stale_authority', 409)
  }
  const digest = await suggestionDigest({
    orgId: m.orgId,
    requestedBy: typeof s.requested_by === 'string' ? s.requested_by : null,
    kind: String(s.kind),
    actionKind,
    payload: p,
  })
  if (typeof s.payload_digest !== 'string' || s.payload_digest !== digest) {
    return fail('payload_mismatch', 409)
  }
  const releaseClaim = () =>
    deps.admin.from('sentinel_suggestions').update({
      status: 'pending',
      resolved_at: null,
      resolved_by: null,
    }).eq('id', s.id).eq('status', 'accepted')
  const { data: claim, error: claimError } = await deps.admin.rpc('sentinel_claim_suggestion', {
    p_id: s.id,
    p_user: m.userId,
    p_role: authority.role,
    p_ceiling: authority.ceiling,
    p_revision: authority.revision,
  })
  if (claimError) return fail('write_failed', 500)
  const claimRow = (claim ?? {}) as Row
  if (claimRow.error) {
    const code = String(claimRow.error)
    return fail(code, code === 'not_found' ? 404 : 409)
  }
  const claimed = (claimRow.suggestion ?? null) as Row | null
  if (!claimed) return fail('not_found', 404)
  const db = m.db
  let refId: string | null = null
  const insert = async (table: string, row: Row) => {
    const { data, error } = await db.from(table).insert({ organization_id: m.orgId, ...row })
      .select('id').single()
    if (error) throw new Error(error.message)
    return ((data ?? {}) as Row).id as string
  }
  try {
    if (s.kind === 'check_add') {
      refId = await insert('sentinel_checks', {
        kind: p.kind,
        title: clip(p.title, 200),
        scope: p.scope ?? {},
        params: p.params ?? {},
        cadence: p.cadence ?? 'daily',
        enabled: checkTier(String(p.kind)) === 0,
        template: 'tpl:suggested',
      })
    } else if (s.kind === 'watch_add') {
      refId = await insert('sentinel_watch', { kind: p.kind, value: clip(p.value, 200) })
    } else if (s.kind === 'vigil_action') {
      const a = parseAction(p)
      if (!a) {
        await releaseClaim()
        return fail('stale', 409)
      }
      switch (a.type) {
        case 'triage_finding': {
          const { data: triaged, error } = await db.from('sentinel_findings').update({
            status: a.status,
            triage_note: a.note,
          })
            .eq('id', a.findingId).eq('organization_id', m.orgId).select('id')
          if (error) throw new Error(error.message)
          if (((triaged ?? []) as unknown[]).length === 0) {
            await releaseClaim()
            return fail('not_found', 404)
          }
          refId = a.findingId
          break
        }
        case 'register_asset':
          refId = await insert('sentinel_assets', {
            kind: a.kind,
            identifier: a.identifier.toLowerCase(),
          })
          break
        case 'add_watch':
          refId = await insert('sentinel_watch', { kind: a.kind, value: a.value })
          break
        case 'create_check':
          // A drafted check arrives disabled.
          refId = await insert('sentinel_checks', {
            kind: a.kind,
            title: a.title,
            scope: { assetIds: a.assetIds },
            params: a.params,
            enabled: false,
            template: 'ai-draft',
          })
          break
        case 'record_attestation':
          refId = await insert('sentinel_attestations', {
            claim: a.claim,
            subject: a.subject,
            asset_id: a.assetId,
          })
          break
        case 'request_probe': {
          const out = await probeNow(deps, net, m, a.assetId, a.checkKind)
          if ('error' in out) {
            await releaseClaim()
            return fail(out.error, 409)
          }
          refId = out.probeRunId
          break
        }
      }
    } else {
      await releaseClaim()
      return fail('not_acceptable', 400)
    }
  } catch (e) {
    await releaseClaim()
    const code = e instanceof Error ? e.message : 'failed'
    return fail(/^[a-z_]+$/.test(code) ? code : 'failed', 409)
  }
  return json({ ref_id: refId })
}

/** The one path that touches the network on a person's ask: an asset id,
    never a target; the same gate and audit as the sweep. */
async function probeNow(
  deps: Deps,
  net: Net,
  m: Member,
  assetId: string,
  checkKind: 'http_surface' | 'port_surface',
): Promise<{ error: string } | { probeRunId: string }> {
  const { data: asset } = await m.db.from('sentinel_assets').select('*').eq('id', assetId)
    .maybeSingle()
  if (!asset) return { error: 'not_found' }
  const a = asset as Row
  const { data: org } = await deps.admin.from('organizations').select('scan_max_tier').eq(
    'id',
    m.orgId,
  ).single()
  const { data: proofs } = await deps.admin.from('sentinel_address_proofs').select('*').eq(
    'asset_id',
    assetId,
  )
  const tier = checkTier(checkKind)
  const reservation = await reserveProbe(deps.admin, {
    organization_id: m.orgId,
    asset_id: assetId,
    tier,
    target: a.identifier,
    actor: 'user',
    requested_by: m.userId,
  })
  if ('error' in reservation) return { error: 'write_failed' }
  const probeId = reservation.reservation.id
  const now = new Date()
  const refused = gate({
    asset: a as unknown as GateAsset,
    ceiling: Number((org as Row | null)?.scan_max_tier ?? 0),
    tier,
    proofs: (proofs ?? []) as unknown as Proof[],
    budget: reservation.reservation.budget,
    now,
  })
  if (refused) {
    await finishProbe(deps.admin, probeId, { status: 'refused', reason: refused, duration_ms: 0 })
    return { error: refused }
  }
  const t0 = Date.now()
  let detail: Row
  try {
    detail = tier === 1
      ? await fetchSurface(net, a as unknown as GateAsset, []).then((o) => ({ status: o.status }))
      : await connectScan(net, a as unknown as GateAsset, (proofs ?? []) as unknown as Proof[], now)
        .then((o) => ({ open: o.open.map((p) => p.port), addresses: o.addresses }))
  } catch (e) {
    // The name resolved to a private address around the request: refused.
    if (!(e instanceof AddressRefused)) throw e
    await finishProbe(deps.admin, probeId, {
      status: 'refused',
      reason: e.reason,
      duration_ms: Date.now() - t0,
    })
    return { error: e.reason }
  }
  await finishProbe(deps.admin, probeId, { status: 'ok', detail, duration_ms: Date.now() - t0 })
  return { probeRunId: probeId }
}
