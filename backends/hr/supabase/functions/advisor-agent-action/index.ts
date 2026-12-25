import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { readJsonObjectResultAtMost } from '../_shared/httpBody.ts'
import { createClient } from 'npm:@supabase/supabase-js@2'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { makeCorsHeaders, withCors } from '../_shared/cors.ts'
import { providerFetch } from '../_shared/providerFetch.ts'
import { proposalAccessError } from '../_shared/proposalAccess.ts'
import {
  actionKindOf,
  advisorAuthority,
  moduleOf,
  proposalDigest,
} from '../_shared/agentAuthorization.ts'
import { validAgentActionPayload } from '../_shared/agentActionPayload.ts'
import {
  approvedExecutionAuthorityError,
  executionFailureHttpStatus,
  executionLeaseInProgress,
  transientExecutionFailure,
} from '../_shared/advisorExecution.ts'

/* Executes one server-filed Advisor proposal after the member's explicit
   approval. The proposal row is the immutable authority object: the client
   supplies only its id; the server derives the actor from the JWT, rereads
   membership/role/module scope/access expiry/ceiling, verifies expiry and
   exact payload identity, claims the row once, then writes through the
   approver's own RLS session. The same fresh membership/module/role/ceiling
   barrier runs before a recovery lease after a crash or uncertain external
   effect; if it no longer authorizes the write, the executing row remains for
   explicit reconciliation rather than becoming a false terminal receipt. */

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

function rowSyncError(error: { message?: string } | null): string | null {
  if (!error) return null
  const message = String(error.message ?? '')
  if (message.includes('key_conflict')) return 'key_conflict'
  if (message.includes('sync_conflict')) return 'sync_conflict'
  if (message.includes('access_denied')) return 'not_allowed'
  if (message.includes('bad_sync_write')) return 'write_failed'
  return 'write_failed'
}

async function rowSyncWrite(
  db: SupabaseClient,
  operationId: string,
  table: string,
  rowId: string,
  orgId: string,
  baseRevision: number | null,
  body: Row,
): Promise<{ ok: true; revision: number } | { ok: false; code: string }> {
  const { data, error } = await db.rpc('hr_row_sync_write', {
    p_operation_id: operationId,
    p_table: table,
    p_row_id: rowId,
    p_organization_id: orgId,
    p_base_revision: baseRevision,
    p_body: body,
  })
  const failure = rowSyncError(error as { message?: string } | null)
  if (failure) return { ok: false, code: failure }
  const revision = Number((data as Row | null)?.revision)
  if (!Number.isFinite(revision)) return { ok: false, code: 'write_failed' }
  return { ok: true, revision }
}

async function executionToken(
  admin: SupabaseClient,
  orgId: string,
  userId: string,
  proposalId: string,
): Promise<string | null> {
  const { data: existing, error: readError } = await admin
    .from('advisor_agent_execution_tokens')
    .select('token')
    .eq('proposal_id', proposalId)
    .maybeSingle()
  if (readError) return null
  const existingToken = str((existing as Row | null)?.token)
  if (existingToken) return existingToken
  const { data, error } = await admin
    .from('advisor_agent_execution_tokens')
    .insert({ proposal_id: proposalId, organization_id: orgId, user_id: userId })
    .select('token')
    .single()
  if (error) return null
  const token = str((data as Row | null)?.token)
  return UUID_RE.test(token) ? token : null
}

async function executeTaskCreate(
  db: SupabaseClient,
  orgId: string,
  proposalId: string,
  executionProof: string,
  p: Row,
): Promise<Execution> {
  const title = clip(p.title, 200)
  if (!title) return { ok: false, code: 'bad_param' }
  const due = clip(p.dueDate, 10)
  if (due && !dayOk(due)) return { ok: false, code: 'bad_param' }
  const write = await rowSyncWrite(db, proposalId, 'compliance_tasks', proposalId, orgId, null, {
    title,
    description: clip(p.details, 4000) || null,
    category: 'general',
    priority: clip(p.priority, 20) || 'medium',
    status: 'open',
    due_at: due || null,
    metadata: { source: 'advisor_action' },
    agent_proposal_id: proposalId,
    _execution_token: executionProof,
  })
  if (!write.ok) return { ok: false, code: write.code }
  return done(proposalId, [item(title, due || undefined)])
}

async function executeTaskComplete(
  db: SupabaseClient,
  orgId: string,
  proposalId: string,
  executionProof: string,
  p: Row,
): Promise<Execution> {
  const targetId = clip(p.targetId, 36)
  if (!UUID_RE.test(targetId)) return { ok: false, code: 'bad_param' }
  const { data, error } = await db
    .from('compliance_tasks')
    .select('id,title,status,sync_revision')
    .eq('organization_id', orgId)
    .eq('id', targetId)
    .maybeSingle()
  if (error) return { ok: false, code: 'read_failed' }
  if (!data) return { ok: false, code: 'not_found' }
  const found = data as Row
  if (found.status === 'cancelled') return { ok: false, code: 'not_found' }
  if (found.status === 'completed') return already(str(found.id), str(found.title))
  const revision = Number(found.sync_revision)
  if (!Number.isFinite(revision)) return { ok: false, code: 'read_failed' }
  const write = await rowSyncWrite(db, proposalId, 'compliance_tasks', targetId, orgId, revision, {
    status: 'completed',
    completed_at: new Date().toISOString(),
    agent_proposal_id: proposalId,
    _execution_token: executionProof,
  })
  if (!write.ok) return { ok: false, code: write.code }
  return done(str(found.id), [item(str(found.title))])
}

async function executeCommunicationLog(
  db: SupabaseClient,
  orgId: string,
  proposalId: string,
  executionProof: string,
  p: Row,
): Promise<Execution> {
  const title = clip(p.title, 200)
  if (!title) return { ok: false, code: 'bad_param' }
  const scheduled = clip(p.scheduledFor, 10)
  if (scheduled && !dayOk(scheduled)) return { ok: false, code: 'bad_param' }
  const status = clip(p.status, 20) || 'draft'
  const write = await rowSyncWrite(db, proposalId, 'hr_communications', proposalId, orgId, null, {
    title,
    audience: clip(p.audience, 200) || null,
    channel: clip(p.channel, 20) || 'other',
    status,
    scheduled_for: scheduled || null,
    sent_on: status === 'sent' ? new Date().toISOString().slice(0, 10) : null,
    note: clip(p.note, 4000) || null,
    agent_proposal_id: proposalId,
    _execution_token: executionProof,
  })
  if (!write.ok) return { ok: false, code: write.code }
  return done(proposalId, [item(title, status)])
}

async function executeCommunicationSent(
  db: SupabaseClient,
  orgId: string,
  proposalId: string,
  executionProof: string,
  p: Row,
  today: string,
): Promise<Execution> {
  if (!dayOk(today)) return { ok: false, code: 'bad_date' }
  const targetId = clip(p.targetId, 36)
  if (!UUID_RE.test(targetId)) return { ok: false, code: 'bad_param' }
  const { data, error } = await db
    .from('hr_communications')
    .select('id,title,status,sync_revision')
    .eq('organization_id', orgId)
    .eq('id', targetId)
    .maybeSingle()
  if (error) return { ok: false, code: 'read_failed' }
  if (!data) return { ok: false, code: 'not_found' }
  const found = data as Row
  if (found.status === 'sent') return already(str(found.id), str(found.title))
  const revision = Number(found.sync_revision)
  if (!Number.isFinite(revision)) return { ok: false, code: 'read_failed' }
  const write = await rowSyncWrite(db, proposalId, 'hr_communications', targetId, orgId, revision, {
    status: 'sent',
    sent_on: today,
    agent_proposal_id: proposalId,
    _execution_token: executionProof,
  })
  if (!write.ok) return { ok: false, code: write.code }
  return done(str(found.id), [item(str(found.title))])
}

async function documentById(
  db: SupabaseClient,
  orgId: string,
  targetId: string,
): Promise<{ doc: Row | null; error: boolean }> {
  const { data, error } = await db
    .from('hr_generated_documents')
    .select('id,ref,title_en,title_fr,status,signature_status,current_version,sync_revision')
    .eq('organization_id', orgId)
    .eq('id', targetId)
    .maybeSingle()
  return { doc: (data as Row | null) ?? null, error: Boolean(error) }
}

async function ensureDocumentAudit(
  db: SupabaseClient,
  orgId: string,
  documentId: string,
  proposalId: string,
): Promise<boolean> {
  const { data, error } = await db
    .from('hr_document_audit_events')
    .select('id')
    .eq('organization_id', orgId)
    .eq('document_id', documentId)
    .eq('event_type', 'review_approved')
    .eq('agent_proposal_id', proposalId)
    .limit(1)
  if (error) return false
  if (rows(data).length > 0) return true
  const { error: insertError } = await db.from('hr_document_audit_events').insert({
    organization_id: orgId,
    document_id: documentId,
    event_type: 'review_approved',
    actor_label: 'Advisor action',
    agent_proposal_id: proposalId,
  })
  return !insertError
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
  if (doc.status === 'approved') {
    if (!(await ensureDocumentAudit(db, orgId, str(doc.id), proposalId))) {
      return { ok: false, code: 'write_failed' }
    }
    return already(str(doc.id), label)
  }
  if (doc.status !== 'draft') return { ok: false, code: 'bad_status' }
  const revision = Number(doc.sync_revision)
  if (!Number.isFinite(revision)) return { ok: false, code: 'read_failed' }
  const write = await rowSyncWrite(
    db,
    proposalId,
    'hr_generated_documents',
    str(doc.id),
    orgId,
    revision,
    { status: 'approved' },
  )
  if (!write.ok) return { ok: false, code: write.code }
  if (!(await ensureDocumentAudit(db, orgId, str(doc.id), proposalId))) {
    return { ok: false, code: 'write_failed' }
  }
  return done(str(doc.id), [item(label)])
}

async function proposalEnvelopeExists(
  db: SupabaseClient,
  orgId: string,
  documentId: string,
  proposalId: string,
  signerName: string,
  email: string,
): Promise<boolean> {
  const { data: auditRows, error: auditError } = await db
    .from('hr_document_audit_events')
    .select('id')
    .eq('organization_id', orgId)
    .eq('document_id', documentId)
    .eq('event_type', 'sent_for_signature')
    .eq('agent_proposal_id', proposalId)
    .limit(1)
  if (auditError || rows(auditRows).length === 0) return false
  const { data: recipientRows, error: recipientError } = await db
    .from('hr_document_recipients')
    .select('id')
    .eq('organization_id', orgId)
    .eq('document_id', documentId)
    .eq('name', signerName)
    .eq('email', email)
    .eq('recipient_type', 'external')
    .limit(1)
  return !recipientError && rows(recipientRows).length > 0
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
  const signerName = clip(p.name, 160) || email.split('@')[0]
  const sendInvite = async () => {
    const invited = await invite({ organization_id: orgId, document_id: targetId, language: lang })
    if (!invited) return { ok: false, code: 'invite_failed' } as Execution
    return done(targetId, [item('', `${signerName} <${email}>`)])
  }

  const { doc, error } = await documentById(db, orgId, targetId)
  if (error) return { ok: false, code: 'read_failed' }
  if (!doc) return { ok: false, code: 'not_found' }
  if (doc.signature_status !== 'not_sent') {
    if (!(await proposalEnvelopeExists(db, orgId, targetId, proposalId, signerName, email))) {
      return { ok: false, code: 'already_sent' }
    }
    const recovered = await sendInvite()
    if (!recovered.ok) return recovered
    return done(str(doc.id), [item(str(doc.ref), `${signerName} <${email}>`)])
  }
  if (doc.status !== 'approved') return { ok: false, code: 'bad_status' }
  const { error: sendError } = await db.rpc('send_hr_document_for_signature', {
    p_document_id: str(doc.id),
    p_signers: [{ name: signerName, email, recipient_type: 'external' }],
    p_actor_label: userEmail || 'Advisor action',
    p_agent_proposal_id: proposalId,
  })
  if (sendError) {
    const message = typeof sendError.message === 'string' ? sendError.message : ''
    if (message === 'not_found') return { ok: false, code: 'not_found' }
    if (message === 'bad_status') {
      if (!(await proposalEnvelopeExists(db, orgId, targetId, proposalId, signerName, email))) {
        return { ok: false, code: 'already_sent' }
      }
      const recovered = await sendInvite()
      if (!recovered.ok) return recovered
      return done(str(doc.id), [item(str(doc.ref), `${signerName} <${email}>`)])
    }
    if (
      message === 'bad_email' ||
      message === 'blank_name' ||
      message === 'no_signers' ||
      message === 'bad_param'
    ) {
      return { ok: false, code: 'bad_param' }
    }
    if (message === 'not_allowed') return { ok: false, code: 'not_allowed' }
    return { ok: false, code: 'write_failed' }
  }
  const invited = await invite({ organization_id: orgId, document_id: str(doc.id), language: lang })
  if (!invited) return { ok: false, code: 'invite_failed' }
  return done(str(doc.id), [item(str(doc.ref), `${signerName} <${email}>`)])
}

async function execute(
  db: SupabaseClient,
  orgId: string,
  userEmail: string,
  proposalId: string,
  executionProof: string,
  toolId: string,
  payload: Row,
  lang: string,
  today: string,
  invite: (body: Row) => Promise<boolean>,
): Promise<Execution> {
  switch (toolId) {
    case 'tasks.create':
      return await executeTaskCreate(db, orgId, proposalId, executionProof, payload)
    case 'tasks.complete':
      return await executeTaskComplete(db, orgId, proposalId, executionProof, payload)
    case 'communications.log':
      return await executeCommunicationLog(db, orgId, proposalId, executionProof, payload)
    case 'communications.mark_sent':
      return await executeCommunicationSent(db, orgId, proposalId, executionProof, payload, today)
    case 'documents.approve':
      return await executeDocumentApprove(db, orgId, proposalId, payload, lang)
    case 'documents.send_for_signature':
      return await executeDocumentSend(db, orgId, userEmail, proposalId, payload, lang, invite)
    default:
      return { ok: false, code: 'unknown_tool' }
  }
}

/* Hard outer transport bound for this endpoint's JSON envelope. Legitimate
   fields are bounded by the endpoint's own validation; this is an
   edge-memory ceiling, not input policy. */
export const ADVISOR_AGENT_ACTION_REQUEST_LIMIT = 64 * 1024

const handler = async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders(req) })
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405)
  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !anonKey || !serviceRoleKey) return json({ error: 'server_config' }, 500)
  const read = await readJsonObjectResultAtMost(req, ADVISOR_AGENT_ACTION_REQUEST_LIMIT)
  if (read.kind === 'too_large') return json({ error: 'request_too_large' }, 413)
  if (read.kind === 'bad_json') return json({ error: 'bad_json' }, 400)
  const body = read.value as Row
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
  if (p.requested_by_user_id !== user.id) return json({ error: 'not_yours' }, 403)
  if (p.payload_digest !== digest) return json({ error: 'payload_mismatch' }, 409)
  if (p.status === 'consumed' || p.status === 'failed') {
    const detail = p.result_detail && typeof p.result_detail === 'object' && !Array.isArray(p.result_detail)
      ? p.result_detail as Row
      : {}
    const detailItems = Array.isArray(detail.items) ? detail.items as { title: string; detail?: string }[] : []
    if (p.status === 'consumed') {
      return json({
        status: str(detail.status) || 'done',
        entity_id: str(p.result_entity_id) || null,
        count: 0,
        items: detailItems,
      })
    }
    const code = str(p.error_code) || 'write_failed'
    const failedStatus = code === 'not_found' ? 404 : code === 'write_failed' ? 500 : 409
    return json({ error: code }, failedStatus)
  }
  const accessError = proposalAccessError(p, user.id, digest, Date.now())
  if (accessError) return json({ error: accessError }, accessError === 'not_yours' ? 403 : 409)
  if (!validAgentActionPayload(toolId, payload)) return json({ error: 'bad_param' }, 409)

  const nowDate = new Date()
  const now = nowDate.toISOString()
  const authority = await advisorAuthority(userClient, orgId, user.id, module)
  const authorityError = approvedExecutionAuthorityError(authority, toolId, actionKind)
  if (authorityError) {
    return json({ error: authorityError }, authorityError === 'authority_unavailable' ? 503 : 403)
  }
  if (p.status === 'pending') {
    const { data: claimed, error: claimError } = await admin
      .from('advisor_agent_proposals')
      .update({
        status: 'executing',
        consumed_at: now,
        consumed_by_user_id: user.id,
        execution_started_at: now,
        execution_lease_at: now,
      })
      .eq('id', proposalId)
      .eq('status', 'pending')
      .select('id')
    if (claimError) return json({ error: 'write_failed' }, 500)
    if (rows(claimed).length === 0) return json({ error: 'execution_in_progress' }, 409)
  } else {
    const leaseText = typeof p.execution_lease_at === 'string' ? p.execution_lease_at : null
    if (executionLeaseInProgress(leaseText, nowDate.getTime())) {
      return json({ error: 'execution_in_progress' }, 409)
    }
    let leasedQuery = admin
      .from('advisor_agent_proposals')
      .update({ execution_lease_at: now })
      .eq('id', proposalId)
      .eq('organization_id', orgId)
      .eq('status', 'executing')
    leasedQuery = leaseText == null
      ? leasedQuery.is('execution_lease_at', null)
      : leasedQuery.eq('execution_lease_at', leaseText)
    const { data: leased, error: leaseError } = await leasedQuery.select('id')
    if (leaseError) return json({ error: 'write_failed' }, 500)
    if (rows(leased).length === 0) return json({ error: 'execution_in_progress' }, 409)
  }

  const proof = await executionToken(admin, orgId, user.id, proposalId)
  if (!proof) return json({ error: 'write_failed' }, 500)

  const invite = async (inviteBody: Row) => {
    try {
      const res = await providerFetch(
        `${supabaseUrl.replace(/\/+$/, '')}/functions/v1/send-signing-invite`,
        {
          method: 'POST',
          redirect: 'error',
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
    user.email ?? '',
    proposalId,
    proof,
    toolId,
    payload,
    lang,
    today,
    invite,
  )
  if (!result.ok) {
    const transient = transientExecutionFailure(result.code)
    const status = executionFailureHttpStatus(result.code, transient)
    if (transient) return json({ error: result.code }, status)
    const { data: failureRows, error: failureError } = await admin
      .from('advisor_agent_proposals')
      .update({
        status: 'failed',
        error_code: result.code,
        result_detail: { status: 'failed', items: [] },
        execution_lease_at: null,
      })
      .eq('id', proposalId)
      .eq('status', 'executing')
      .select('id')
    if (failureError || rows(failureRows).length === 0) return json({ error: 'write_failed' }, 502)
    return json({ error: result.code }, status)
  }
  const { data: receiptRows, error: receiptError } = await admin
    .from('advisor_agent_proposals')
    .update({
      status: 'consumed',
      result_entity_id: result.entityId ?? null,
      result_detail: { status: result.status, items: result.items ?? [] },
      execution_lease_at: null,
    })
    .eq('id', proposalId)
    .eq('status', 'executing')
    .select('id')
  if (receiptError || rows(receiptRows).length === 0) return json({ error: 'write_failed' }, 502)
  return json({
    status: result.status,
    entity_id: result.entityId ?? null,
    count: 0,
    items: result.items ?? [],
  })
}

Deno.serve(async (req) => withCors(req, await handler(req)))
