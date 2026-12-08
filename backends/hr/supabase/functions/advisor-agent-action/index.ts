import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { makeCorsHeaders } from '../_shared/cors.ts'
import { proposalAccessError } from '../_shared/proposalAccess.ts'
import {
  actionKindOf,
  advisorAuthority,
  ceilingAllows,
  moduleOf,
  proposalDigest,
  roleWrites,
  sha256Hex,
} from '../_shared/agentAuthorization.ts'
import { validAgentActionPayload } from '../_shared/agentActionPayload.ts'

/* Executes one server-filed Advisor proposal after the member's explicit
   approval. The proposal row is the immutable authority object: the client
   supplies only its id; the server derives the actor from the JWT, rereads
   membership/role/module scope/access expiry/ceiling, verifies expiry and
   exact payload identity, claims the row once, then writes through the
   approver's own RLS session. */

const CORS = { allowHeaders: 'authorization, x-client-info, apikey, content-type' }
const corsHeaders = makeCorsHeaders(CORS)
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

type Row = Record<string, unknown>
type Execution =
  | {
      ok: true
      status: 'done' | 'already'
      entityId?: string
      items?: { title: string; detail?: string }[]
    }
  | { ok: false; code: string }

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(), 'Content-Type': 'application/json' },
  })
}

const str = (v: unknown) => (typeof v === 'string' ? v : '')
const rows = (v: unknown) => (Array.isArray(v) ? (v as Row[]) : [])
const clip = (v: unknown, n: number) => str(v).trim().slice(0, n)

function dayOk(v: string): boolean {
  return /^\d{4}-\d{2}-\d{2}$/.test(v)
}

function emailOk(v: string): boolean {
  const [local, domain] = v.split('@')
  return Boolean(local) && Boolean(domain?.includes('.')) && !/\s/.test(v)
}

function item(title: string, detail?: string) {
  return detail ? { title, detail } : { title }
}

function done(entityId: string | null, items: { title: string; detail?: string }[]): Execution {
  return { ok: true, status: 'done', entityId: entityId ?? undefined, items }
}

function already(entityId: string | null, title: string): Execution {
  return { ok: true, status: 'already', entityId: entityId ?? undefined, items: [item(title)] }
}

async function executeTaskCreate(
  db: SupabaseClient,
  orgId: string,
  userId: string,
  proposalId: string,
  p: Row,
): Promise<Execution> {
  const title = clip(p.title, 200)
  if (!title) return { ok: false, code: 'bad_param' }
  const due = clip(p.dueDate, 10)
  if (due && !dayOk(due)) return { ok: false, code: 'bad_param' }
  const { data, error } = await db
    .from('compliance_tasks')
    .insert({
      organization_id: orgId,
      title,
      description: clip(p.details, 4000) || null,
      category: 'general',
      priority: clip(p.priority, 20) || 'medium',
      status: 'open',
      due_at: due || null,
      created_by: userId,
      metadata: { source: 'advisor_action' },
      agent_proposal_id: proposalId,
    })
    .select('id')
    .single()
  if (error) return { ok: false, code: 'write_failed' }
  return done(str(data?.id), [item(title, due || undefined)])
}

async function executeTaskComplete(db: SupabaseClient, orgId: string, p: Row): Promise<Execution> {
  const targetId = clip(p.targetId, 36)
  if (!UUID_RE.test(targetId)) return { ok: false, code: 'bad_param' }
  const { data, error } = await db
    .from('compliance_tasks')
    .select('id,title,status')
    .eq('organization_id', orgId)
    .eq('id', targetId)
    .maybeSingle()
  if (error) return { ok: false, code: 'read_failed' }
  if (!data) return { ok: false, code: 'not_found' }
  const found = data as Row
  if (found.status === 'cancelled') return { ok: false, code: 'not_found' }
  if (found.status === 'completed') return already(str(found.id), str(found.title))
  const now = new Date().toISOString()
  const { error: writeError } = await db
    .from('compliance_tasks')
    .update({ status: 'completed', completed_at: now, updated_at: now })
    .eq('id', targetId)
    .eq('organization_id', orgId)
  if (writeError) return { ok: false, code: 'write_failed' }
  return done(str(found.id), [item(str(found.title))])
}

async function executeCommunicationLog(
  db: SupabaseClient,
  orgId: string,
  userId: string,
  proposalId: string,
  p: Row,
): Promise<Execution> {
  const title = clip(p.title, 200)
  if (!title) return { ok: false, code: 'bad_param' }
  const scheduled = clip(p.scheduledFor, 10)
  if (scheduled && !dayOk(scheduled)) return { ok: false, code: 'bad_param' }
  const status = clip(p.status, 20) || 'draft'
  const { data, error } = await db
    .from('hr_communications')
    .insert({
      organization_id: orgId,
      title,
      audience: clip(p.audience, 200) || null,
      channel: clip(p.channel, 20) || 'other',
      status,
      scheduled_for: scheduled || null,
      sent_on: status === 'sent' ? new Date().toISOString().slice(0, 10) : null,
      note: clip(p.note, 4000) || null,
      created_by: userId,
      agent_proposal_id: proposalId,
    })
    .select('id')
    .single()
  if (error) return { ok: false, code: 'write_failed' }
  return done(str(data?.id), [item(title, status)])
}

async function executeCommunicationSent(
  db: SupabaseClient,
  orgId: string,
  p: Row,
  today: string,
): Promise<Execution> {
  if (!dayOk(today)) return { ok: false, code: 'bad_date' }
  const targetId = clip(p.targetId, 36)
  if (!UUID_RE.test(targetId)) return { ok: false, code: 'bad_param' }
  const { data, error } = await db
    .from('hr_communications')
    .select('id,title,status')
    .eq('organization_id', orgId)
    .eq('id', targetId)
    .maybeSingle()
  if (error) return { ok: false, code: 'read_failed' }
  if (!data) return { ok: false, code: 'not_found' }
  const found = data as Row
  if (found.status === 'sent') return already(str(found.id), str(found.title))
  const { error: writeError } = await db
    .from('hr_communications')
    .update({ status: 'sent', sent_on: today, updated_at: new Date().toISOString() })
    .eq('id', targetId)
    .eq('organization_id', orgId)
  if (writeError) return { ok: false, code: 'write_failed' }
  return done(str(found.id), [item(str(found.title))])
}

async function documentById(
  db: SupabaseClient,
  orgId: string,
  targetId: string,
): Promise<{ doc: Row | null; error: boolean }> {
  const { data, error } = await db
    .from('hr_generated_documents')
    .select('id,ref,title_en,title_fr,status,signature_status,current_version')
    .eq('organization_id', orgId)
    .eq('id', targetId)
    .maybeSingle()
  return { doc: (data as Row | null) ?? null, error: Boolean(error) }
}

async function executeDocumentApprove(
  db: SupabaseClient,
  orgId: string,
  proposalId: string,
  p: Row,
  lang: string,
): Promise<Execution> {
  const targetId = clip(p.targetId, 36)
  if (!UUID_RE.test(targetId)) return { ok: false, code: 'bad_param' }
  const { doc, error } = await documentById(db, orgId, targetId)
  if (error) return { ok: false, code: 'read_failed' }
  if (!doc) return { ok: false, code: 'not_found' }
  const label = `${str(doc.ref)} — ${str(lang === 'fr' ? doc.title_fr : doc.title_en)}`
  if (doc.status === 'approved') return already(str(doc.id), label)
  if (doc.status !== 'draft') return { ok: false, code: 'bad_status' }
  const now = new Date().toISOString()
  const { error: writeError } = await db
    .from('hr_generated_documents')
    .update({ status: 'approved', updated_at: now })
    .eq('id', str(doc.id))
    .eq('organization_id', orgId)
    .eq('status', 'draft')
  if (writeError) return { ok: false, code: 'write_failed' }
  await db.from('hr_document_audit_events').insert({
    organization_id: orgId,
    document_id: str(doc.id),
    event_type: 'review_approved',
    actor_label: 'Advisor action',
    agent_proposal_id: proposalId,
  })
  return done(str(doc.id), [item(label)])
}

async function executeDocumentSend(
  db: SupabaseClient,
  orgId: string,
  userEmail: string,
  proposalId: string,
  p: Row,
  lang: string,
  invite: (body: Row) => Promise<boolean>,
): Promise<Execution> {
  const email = clip(p.email, 200)
  if (!emailOk(email)) return { ok: false, code: 'bad_email' }
  const targetId = clip(p.targetId, 36)
  if (!UUID_RE.test(targetId)) return { ok: false, code: 'bad_param' }
  const { doc, error } = await documentById(db, orgId, targetId)
  if (error) return { ok: false, code: 'read_failed' }
  if (!doc) return { ok: false, code: 'not_found' }
  if (doc.signature_status !== 'not_sent') return { ok: false, code: 'already_sent' }
  if (doc.status !== 'approved') return { ok: false, code: 'bad_status' }
  const version = Number(doc.current_version ?? 1)
  const { data: versions, error: versionError } = await db
    .from('hr_document_versions')
    .select('content_json')
    .eq('organization_id', orgId)
    .eq('document_id', str(doc.id))
    .eq('version_number', version)
    .maybeSingle()
  if (versionError || !versions) return { ok: false, code: 'not_found' }
  const hash = await sha256Hex(JSON.stringify((versions as Row).content_json ?? {}))
  const signatureId = crypto.randomUUID()
  const envelope = `ENV-${crypto.randomUUID().replaceAll('-', '').slice(0, 8).toUpperCase()}`
  const now = new Date().toISOString()
  const signerName = clip(p.name, 160) || email.split('@')[0]
  const { error: signatureError } = await db.from('hr_document_signatures').insert({
    id: signatureId,
    organization_id: orgId,
    document_id: str(doc.id),
    provider: 'dutiva_embedded',
    external_envelope_id: envelope,
    status: 'sent',
    sent_at: now,
    content_hash: hash,
  })
  if (signatureError) return { ok: false, code: 'write_failed' }
  const undo = async () => {
    await db
      .from('hr_document_recipients')
      .delete()
      .eq('signature_id', signatureId)
      .eq('organization_id', orgId)
    await db
      .from('hr_document_signatures')
      .delete()
      .eq('id', signatureId)
      .eq('organization_id', orgId)
  }
  const { error: recipientError } = await db.from('hr_document_recipients').insert({
    organization_id: orgId,
    document_id: str(doc.id),
    signature_id: signatureId,
    recipient_type: 'external',
    name: signerName,
    email,
    signing_order: 1,
    status: 'pending',
  })
  if (recipientError) {
    await undo()
    return { ok: false, code: 'write_failed' }
  }
  const { error: docError } = await db
    .from('hr_generated_documents')
    .update({ status: 'sent_for_signature', signature_status: 'sent', updated_at: now })
    .eq('id', str(doc.id))
    .eq('organization_id', orgId)
    .eq('signature_status', 'not_sent')
  if (docError) {
    await undo()
    return { ok: false, code: 'write_failed' }
  }
  await db.from('hr_document_audit_events').insert({
    organization_id: orgId,
    document_id: str(doc.id),
    event_type: 'sent_for_signature',
    actor_label: userEmail || 'Advisor action',
    meta: `${envelope} · hash ${hash.slice(0, 12)}`,
    agent_proposal_id: proposalId,
  })
  const invited = await invite({ organization_id: orgId, document_id: str(doc.id), language: lang })
  if (!invited) return { ok: false, code: 'invite_failed' }
  return done(str(doc.id), [item(str(doc.ref), `${signerName} <${email}>`)])
}

async function execute(
  db: SupabaseClient,
  orgId: string,
  userId: string,
  userEmail: string,
  proposalId: string,
  toolId: string,
  payload: Row,
  lang: string,
  today: string,
  invite: (body: Row) => Promise<boolean>,
): Promise<Execution> {
  switch (toolId) {
    case 'tasks.create':
      return await executeTaskCreate(db, orgId, userId, proposalId, payload)
    case 'tasks.complete':
      return await executeTaskComplete(db, orgId, payload)
    case 'communications.log':
      return await executeCommunicationLog(db, orgId, userId, proposalId, payload)
    case 'communications.mark_sent':
      return await executeCommunicationSent(db, orgId, payload, today)
    case 'documents.approve':
      return await executeDocumentApprove(db, orgId, proposalId, payload, lang)
    case 'documents.send_for_signature':
      return await executeDocumentSend(db, orgId, userEmail, proposalId, payload, lang, invite)
    default:
      return { ok: false, code: 'unknown_tool' }
  }
}

const handler = async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders(req) })
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405)
  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !anonKey || !serviceRoleKey) return json({ error: 'server_config' }, 500)
  let body: Row
  try {
    body = await req.json()
  } catch {
    return json({ error: 'bad_json' }, 400)
  }
  const orgId = str(body.organization_id)
  const proposalId = str(body.proposal_id)
  const lang = str(body.lang) === 'fr' ? 'fr' : 'en'
  const today = clip(body.today, 10)
  if (!UUID_RE.test(orgId) || !UUID_RE.test(proposalId)) return json({ error: 'bad_request' }, 400)
  const authHeader = req.headers.get('Authorization') ?? ''
  if (!authHeader.startsWith('Bearer ')) return json({ error: 'not_signed_in' }, 401)
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  })
  const token = authHeader.replace('Bearer ', '')
  const { data: userData, error: userError } = await userClient.auth.getUser(token)
  const user = userData?.user
  if (userError || !user) return json({ error: 'not_signed_in' }, 401)
  const admin = createClient(supabaseUrl, serviceRoleKey)
  const { data: proposal, error: proposalError } = await admin
    .from('advisor_agent_proposals')
    .select('*')
    .eq('id', proposalId)
    .eq('organization_id', orgId)
    .maybeSingle()
  if (proposalError) return json({ error: 'read_failed' }, 500)
  if (!proposal) return json({ error: 'not_found' }, 404)
  const p = proposal as Row
  if (body.withdraw === true) {
    if (p.requested_by_user_id !== user.id) return json({ error: 'not_yours' }, 403)
    if (p.status === 'withdrawn') return json({ status: 'already' })
    if (p.status !== 'pending') return json({ error: 'not_pending' }, 409)
    const { data: withdrawn, error: withdrawError } = await admin
      .from('advisor_agent_proposals')
      .update({ status: 'withdrawn' })
      .eq('id', proposalId)
      .eq('status', 'pending')
      .select('id')
    if (withdrawError) return json({ error: 'write_failed' }, 500)
    if (rows(withdrawn).length === 0) return json({ error: 'not_pending' }, 409)
    return json({ status: 'withdrawn' })
  }
  const toolId = str(p.tool_id)
  const actionKind = actionKindOf(toolId)
  const module = moduleOf(toolId)
  const payload = (p.payload ?? {}) as Row
  const digest = await proposalDigest({
    orgId,
    requestedByUserId: user.id,
    toolId,
    actionKind,
    payload,
  })
  const accessError = proposalAccessError(p, user.id, digest, Date.now())
  if (accessError) return json({ error: accessError }, accessError === 'not_yours' ? 403 : 409)
  if (!validAgentActionPayload(toolId, payload)) return json({ error: 'bad_param' }, 409)
  const authority = await advisorAuthority(userClient, orgId, user.id, module)
  if (!authority || !authority.moduleAllowed || !roleWrites(toolId, authority.role)) {
    return json(
      { error: authority ? 'not_allowed' : 'authority_unavailable' },
      authority ? 403 : 503,
    )
  }
  if (!ceilingAllows(authority.ceiling, actionKind, 'approved_execution')) {
    return json({ error: 'org_ceiling' }, 403)
  }
  const now = new Date().toISOString()
  const { data: claimed, error: claimError } = await admin
    .from('advisor_agent_proposals')
    .update({ status: 'consumed', consumed_at: now, consumed_by_user_id: user.id })
    .eq('id', proposalId)
    .eq('status', 'pending')
    .select('id')
  if (claimError) return json({ error: 'write_failed' }, 500)
  if (rows(claimed).length === 0) return json({ error: 'not_pending' }, 409)

  const invite = async (inviteBody: Row) => {
    try {
      const res = await fetch(
        `${supabaseUrl.replace(/\/+$/, '')}/functions/v1/send-signing-invite`,
        {
          method: 'POST',
          headers: { 'content-type': 'application/json', authorization: authHeader },
          body: JSON.stringify({
            ...inviteBody,
            actor_label: user.email ?? '',
            recipient_id: null,
          }),
        },
      )
      return res.ok
    } catch {
      return false
    }
  }
  const result = await execute(
    userClient,
    orgId,
    user.id,
    user.email ?? '',
    proposalId,
    toolId,
    payload,
    lang,
    today,
    invite,
  )
  if (!result.ok) {
    await admin
      .from('advisor_agent_proposals')
      .update({ status: 'failed', error_code: result.code })
      .eq('id', proposalId)
    const status = result.code === 'not_found' ? 404 : result.code === 'write_failed' ? 500 : 409
    return json({ error: result.code }, status)
  }
  await admin
    .from('advisor_agent_proposals')
    .update({
      result_entity_id: result.entityId ?? null,
      result_detail: { status: result.status, items: result.items ?? [] },
    })
    .eq('id', proposalId)
  return json({
    status: result.status,
    entity_id: result.entityId ?? null,
    count: 0,
    items: result.items ?? [],
  })
}

Deno.serve(handler)
