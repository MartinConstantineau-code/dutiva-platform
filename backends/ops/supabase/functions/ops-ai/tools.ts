/* Helm's tool registry (HELM.md, Agentic by design): every capability a
   declared tool with a param contract, a module, and a risk tier —

     read    returns the organization's rows, run during the turn on the
             member's own client (RLS)
     draft   writes a reviewable artifact that lands as a draft (a comms
             draft, a proposed plan, a draft document or knowledge entry, an
             unconfirmed memory), run during the turn, undoable
     commit  mutates the organization's rows through the module's own
             tables; filed as a helm_proposals row and run only by
             confirm-proposal, under the confirming member's own session

   The member's tier (decided from their role on the server) chooses which
   tools the model is even told of (`toolsFor`). What must not run is never
   defined here: no tool sends, transmits, deletes, decides an approval,
   moves a filing's date-driven status, or certifies anything. */

import type { ActionKind } from '../_shared/agentAuthorization.ts'
import type { Member } from '../_shared/auth.ts'
import type { Db } from '../_shared/deps.ts'
import { dbErrorCode, type Lang } from '../_shared/http.ts'
import { canReach, canWrite, type Module, RANK, tierOf } from '../_shared/reach.ts'
import { type Params, type Schema, validateParams } from './params.ts'

export type Risk = 'read' | 'draft' | 'commit'
type Row = Record<string, unknown>

export interface ToolCtx {
  m: Member
  admin: Db
  now: Date
  /** Stable server-generated identity of a confirmed proposal. It is both
      the row-sync operation id and the id of the single row/run the action
      creates, so recovering a lost response cannot mint a second effect. */
  executionId?: string
  /** True only when an already-claimed proposal is being recovered. */
  recovering?: boolean
}

/** What a draft wrote (for undo) or a commit changed. */
export interface Ref {
  table: string
  id: string
  wrote: Row
}

export type ToolResult =
  | { ok: true; rows?: Row[]; result?: Row; ref?: Ref }
  | { ok: false; error: string }

/** One-use proof that this draft came through ops-ai, filed by the service
    role and consumed by the database in the draft's transaction. The write
    itself still goes through the member's own JWT. */
async function helmWriteToken(ctx: ToolCtx, kind: 'comms' | 'plan' | 'document'): Promise<string | null> {
  const { data, error } = await ctx.admin.from('helm_write_tokens').insert({
    organization_id: ctx.m.orgId,
    user_id: ctx.m.userId,
    kind,
  }).select('id').single()
  if (error) return null
  return s((data as Row | null)?.id) || null
}

export interface Tool {
  id: string
  risk: Risk
  /** The module whose reach and write floor apply; `entities` is finance or
      governance (an entity is keyed on by both); null: no module (a memory). */
  module: Module | 'entities' | null
  /** Governing tier only (owner, admin): member-administering tools. */
  governing?: boolean
  about: string
  /** A read tool's table, so the records it returns can be cited. */
  table?: string
  params: Schema
  /** What the confirm card says, from the params (never the model's prose). */
  describe: (p: Params) => { en: string; fr: string }
  run: (ctx: ToolCtx, p: Params) => Promise<ToolResult>
}

const s = (v: unknown) => (typeof v === 'string' ? v : v == null ? '' : String(v))
const q = (v: unknown, n = 80) => {
  const t = s(v)
  return t.length > n ? `${t.slice(0, n - 1)}…` : t
}
const like = (v: unknown) => `%${s(v).replace(/[\\%_]/g, (c) => `\\${c}`)}%`
const days = (now: Date, n: number) => new Date(now.getTime() + n * 86_400_000).toISOString()

const sameInstant = (a: unknown, b: unknown) => {
  const x = new Date(s(a)).getTime()
  const y = new Date(s(b)).getTime()
  return !Number.isNaN(x) && x === y
}

/** A recovered execution id proves nothing by itself: the row it names must
    carry the exact facts the confirmed proposal intended. Server-stamped
    attribution, timestamps assigned by triggers and unrelated columns are
    not part of the payload comparison. */
function rowMatchesPayload(row: Row, payload: Row): boolean {
  return Object.entries(payload).every(([key, value]) => {
    const actual = row[key]
    if (value == null) return actual == null
    if (key.endsWith('_at')) return sameInstant(actual, value)
    if (typeof value === 'object') return JSON.stringify(actual) === JSON.stringify(value)
    return String(actual ?? '') === String(value)
  })
}

async function insertOne(
  ctx: ToolCtx,
  table: string,
  row: Row,
): Promise<string | { error: string }> {
  const rowId = ctx.executionId ?? crypto.randomUUID()
  const operationId = ctx.executionId ?? crypto.randomUUID()
  if (ctx.executionId) {
    const { data: existing } = await ctx.m.db.from(table).select('*').eq('id', rowId).eq(
      'organization_id',
      ctx.m.orgId,
    ).maybeSingle()
    if (existing) {
      return rowMatchesPayload(existing as Row, row)
        ? String((existing as Row).id)
        : { error: 'key_conflict' }
    }
  }
  const { data, error } = await ctx.m.db.rpc('ops_row_sync_write', {
    p_operation_id: operationId,
    p_table: table,
    p_row_id: rowId,
    p_organization_id: ctx.m.orgId,
    p_base_revision: null,
    p_action: 'insert',
    p_body: row,
  })
  if (error) {
    if (ctx.executionId) {
      const { data: existing } = await ctx.m.db.from(table).select('*').eq('id', rowId).eq(
        'organization_id',
        ctx.m.orgId,
      ).maybeSingle()
      if (existing && rowMatchesPayload(existing as Row, row)) return String((existing as Row).id)
    }
    return { error: dbErrorCode(error) }
  }
  const out = (data ?? {}) as Row
  const id = s(out.row_id)
  return id || { error: 'write_failed' }
}

async function updateOne(
  ctx: ToolCtx,
  table: string,
  id: string,
  values: Row,
  guard?: (row: Row) => string | null,
  recovered?: (row: Row) => boolean,
): Promise<ToolResult> {
  const readRow = async () =>
    await ctx.m.db.from(table).select('*').eq('id', id).eq(
      'organization_id',
      ctx.m.orgId,
    ).maybeSingle()
  const { data: row, error: re } = await readRow()
  if (re) return { ok: false, error: 'read_failed' }
  if (!row) return { ok: false, error: 'not_found' }
  const current = row as Row
  if (ctx.recovering && recovered?.(current)) {
    return { ok: true, result: { table, id, ...values } }
  }
  const refused = guard?.(current)
  if (refused) return { ok: false, error: refused }
  const baseRevision = typeof current.sync_revision === 'number'
    ? current.sync_revision
    : Number.parseInt(s(current.sync_revision) || '1', 10)
  const operationId = ctx.executionId ?? crypto.randomUUID()
  const { error } = await ctx.m.db.rpc('ops_row_sync_write', {
    p_operation_id: operationId,
    p_table: table,
    p_row_id: id,
    p_organization_id: ctx.m.orgId,
    p_base_revision: baseRevision,
    p_action: 'update',
    p_body: values,
  })
  if (error) {
    if (ctx.recovering && recovered) {
      const again = await readRow()
      if (again.data && recovered(again.data as Row)) {
        return { ok: true, result: { table, id, ...values } }
      }
    }
    return { ok: false, error: dbErrorCode(error) }
  }
  return { ok: true, result: { table, id, ...values } }
}

async function read(
  ctx: ToolCtx,
  table: string,
  cols: string,
  // The Supabase builder's own types are too deep to name here.
  // deno-lint-ignore no-explicit-any
  shape: (qb: any) => unknown,
): Promise<ToolResult> {
  const base = ctx.m.db.from(table).select(cols).eq('organization_id', ctx.m.orgId)
  const { data, error } = await (shape(base) as PromiseLike<{ data: unknown; error: unknown }>)
  if (error) return { ok: false, error: 'read_failed' }
  return { ok: true, rows: (data ?? []) as Row[] }
}

/** A contact's identity, as the core's `ops_dedupe_key`: the lower-cased
    email, else the name folded (case, accents, punctuation, spacing), `|`
    and the company's id. */
export function dedupeKey(name: string, email: string, companyId: string | null): string {
  const e = email.trim().toLowerCase()
  if (e !== '') return e
  const folded = name.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase().replace(
    /[^\p{L}\p{N}]/gu,
    ' ',
  ).split(/\s+/).filter((w) => w !== '').join(' ')
  return [...`${folded}|${(companyId ?? '').trim().toLowerCase()}`].slice(0, 500).join('')
}

/** The lower-case hex SHA-256 of a text's UTF-8 bytes (the core's
    `ops_content_hash`; the CHECK on document_versions). */
export async function contentHash(text: string): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)))
  return [...d].map((b) => b.toString(16).padStart(2, '0')).join('')
}

const OPEN_TASK = ['open', 'in_progress', 'blocked']
const TASK_STATUSES = ['open', 'in_progress', 'blocked', 'done', 'cancelled'] as const
const PRIORITIES = ['low', 'normal', 'high', 'urgent'] as const
const CHANNELS = ['email', 'letter', 'message', 'call', 'other'] as const
const SUBJECTS = [
  'crm_opportunities',
  'comms_drafts',
  'tasks',
  'plans',
  'workflows',
  'documents',
  'knowledge_entries',
  'finance_movements',
  'finance_deals',
  'finance_commitments',
  'finance_capital_calls',
  'finance_decisions',
  'gov_records',
  'gov_decisions',
  'gov_filings',
] as const
const LINKABLE = [
  'crm_companies',
  'crm_contacts',
  'crm_opportunities',
  'comms_log',
  'tasks',
  'plans',
  'workflows',
  'approvals',
  'knowledge_entries',
  'finance_entities',
  'finance_parties',
  'finance_accounts',
  'finance_deals',
  'finance_commitments',
  'finance_capital_calls',
  'finance_holdings',
  'finance_decisions',
  'gov_records',
  'gov_decisions',
  'gov_officers',
  'gov_shareholders',
  'gov_filings',
] as const

const noSummary = (en: string, fr: string) => () => ({ en, fr })

export const TOOLS: Tool[] = [
  /* ── read ── */
  {
    id: 'relationships.find_contacts',
    risk: 'read',
    table: 'crm_contacts',
    module: 'relationships',
    about: 'contacts whose name matches',
    params: { query: { t: 'str', max: 100, req: true } },
    describe: noSummary('Find contacts', 'Trouver des contacts'),
    run: (ctx, p) =>
      read(
        ctx,
        'crm_contacts',
        'id, name, email, phone, title, company_id',
        (b) => b.is('merged_into_id', null).ilike('name', like(p.query)).order('name').limit(20),
      ),
  },
  {
    id: 'relationships.pipeline',
    risk: 'read',
    table: 'crm_opportunities',
    module: 'relationships',
    about: 'open opportunities with their stage and value',
    params: {},
    describe: noSummary('Read the pipeline', 'Lire le pipeline'),
    run: (ctx) =>
      read(
        ctx,
        'crm_opportunities',
        'id, title, stage, value::text, currency, expected_close, company_id',
        (b) => b.not('stage', 'in', '(won,lost)').order('expected_close').limit(30),
      ),
  },
  {
    id: 'work.tasks',
    risk: 'read',
    table: 'tasks',
    module: 'work',
    about: 'tasks (open ones unless a status is named), optionally mine or due soon',
    params: {
      status: { t: 'enum', of: TASK_STATUSES },
      mine: { t: 'bool' },
      due_within_days: { t: 'int', min: 0, max: 365 },
    },
    describe: noSummary('Read tasks', 'Lire les tâches'),
    run: (ctx, p) =>
      read(ctx, 'tasks', 'id, title, status, priority, due_at, assignee_member_id', (b) => {
        let x = p.status ? b.eq('status', p.status) : b.in('status', OPEN_TASK)
        if (p.mine) x = x.eq('assignee_member_id', ctx.m.memberId)
        if (typeof p.due_within_days === 'number') {
          x = x.lte('due_at', days(ctx.now, p.due_within_days))
        }
        return x.order('due_at').limit(30)
      }),
  },
  {
    id: 'work.approvals',
    risk: 'read',
    table: 'approvals',
    module: 'work',
    about: 'pending approvals',
    params: {},
    describe: noSummary('Read pending approvals', 'Lire les approbations en attente'),
    run: (ctx) =>
      read(
        ctx,
        'approvals',
        'id, subject_type, subject_id, requested_by_member_id, note, created_at',
        (b) => b.eq('status', 'pending').order('created_at').limit(30),
      ),
  },
  {
    id: 'records.find_documents',
    risk: 'read',
    table: 'documents',
    module: 'records',
    about: 'documents whose title matches',
    params: { query: { t: 'str', max: 100, req: true } },
    describe: noSummary('Find documents', 'Trouver des documents'),
    run: (ctx, p) =>
      read(
        ctx,
        'documents',
        'id, title, status, folder_path, kind, current_version_id',
        (b) => b.ilike('title', like(p.query)).order('title').limit(20),
      ),
  },
  {
    id: 'records.knowledge',
    risk: 'read',
    table: 'knowledge_entries',
    module: 'records',
    about: "the organization's active knowledge entries (SOPs) whose title matches",
    params: { query: { t: 'str', max: 100, req: true } },
    describe: noSummary('Read knowledge entries', 'Lire les fiches de connaissances'),
    run: async (ctx, p) => {
      const r = await read(
        ctx,
        'knowledge_entries',
        'id, title, kind, body_en, body_fr, reviewed_at',
        (b) => b.eq('status', 'active').ilike('title', like(p.query)).order('title').limit(10),
      )
      if (!r.ok || !r.rows) return r
      const rows = r.rows.map((k) => ({
        ...k,
        body_en: s(k.body_en).slice(0, 1500),
        body_fr: s(k.body_fr).slice(0, 1500),
      }))
      return { ok: true, rows }
    },
  },
  {
    id: 'entities.list',
    risk: 'read',
    table: 'finance_entities',
    module: 'entities',
    about: "the organization's legal entities",
    params: {},
    describe: noSummary('Read the entities', 'Lire les entités'),
    run: (ctx) =>
      read(
        ctx,
        'finance_entities',
        'id, legal_name, legal_form, jurisdiction, parent_entity_id, ownership_pct::text',
        (b) => b.order('legal_name').limit(50),
      ),
  },
  {
    id: 'finance.commitments',
    risk: 'read',
    table: 'finance_commitments',
    module: 'finance',
    about: 'capital commitments: committed, called, currency, next call',
    params: {},
    describe: noSummary('Read the commitments', 'Lire les engagements'),
    run: (ctx) =>
      read(
        ctx,
        'finance_commitments',
        'id, party_id, entity_id, committed::text, called::text, currency, next_call_date',
        (b) => b.order('next_call_date').limit(50),
      ),
  },
  {
    id: 'governance.filings',
    risk: 'read',
    table: 'gov_filings',
    module: 'governance',
    about: 'filings not yet recorded as filed, optionally due soon',
    params: { due_within_days: { t: 'int', min: 0, max: 730 } },
    describe: noSummary('Read the filings', 'Lire les déclarations'),
    run: (ctx, p) =>
      read(ctx, 'gov_filings', 'id, entity_id, kind, jurisdiction, due_at, status', (b) => {
        let x = b.neq('status', 'filed')
        if (typeof p.due_within_days === 'number') {
          x = x.lte('due_at', days(ctx.now, p.due_within_days).slice(0, 10))
        }
        return x.order('due_at').limit(50)
      }),
  },

  /* ── draft: lands as a draft a person reviews ── */
  {
    id: 'comms.draft',
    risk: 'draft',
    module: 'relationships',
    about: 'a correspondence draft (never sent: the member sends it from their own mail)',
    params: {
      subject: { t: 'str', max: 300, req: true },
      body_en: { t: 'text', max: 8000 },
      body_fr: { t: 'text', max: 8000 },
      to_address: { t: 'email' },
      channel: { t: 'enum', of: CHANNELS },
    },
    describe: (p) => ({
      en: `Draft "${q(p.subject)}" for review`,
      fr: `Rédiger « ${q(p.subject)} » pour révision`,
    }),
    run: async (ctx, p) => {
      if (!p.body_en && !p.body_fr) return { ok: false, error: 'bad_params' }
      const wrote = {
        channel: p.channel ?? 'email',
        subject: p.subject,
        body_en: p.body_en ?? '',
        body_fr: p.body_fr ?? '',
        to_address: p.to_address ?? '',
        status: 'draft',
        origin: 'helm',
      }
      const token = await helmWriteToken(ctx, 'comms')
      if (!token) return { ok: false, error: 'write_failed' }
      const { data, error } = await ctx.m.db.rpc('ops_helm_draft_comms', {
        p_org: ctx.m.orgId,
        p_channel: wrote.channel,
        p_subject: wrote.subject,
        p_body_en: wrote.body_en,
        p_body_fr: wrote.body_fr,
        p_to_address: wrote.to_address,
        p_token: token,
      })
      if (error) return { ok: false, error: dbErrorCode(error) }
      const out = (data ?? {}) as Row
      if (typeof out.error === 'string') return { ok: false, error: out.error }
      const id = s(out.id)
      if (!id) return { ok: false, error: 'write_failed' }
      return { ok: true, ref: { table: 'comms_drafts', id, wrote }, result: { comms_draft_id: id } }
    },
  },
  {
    id: 'plans.draft',
    risk: 'draft',
    module: 'work',
    about: 'a proposed plan with ordered steps (activated only by a person)',
    params: { title: { t: 'str', max: 300, req: true }, steps: { t: 'steps', max: 30, req: true } },
    describe: (p) => ({
      en: `Propose the plan "${q(p.title)}"`,
      fr: `Proposer le plan « ${q(p.title)} »`,
    }),
    run: async (ctx, p) => {
      const wrote = { title: p.title, status: 'proposed', origin: 'helm' }
      const token = await helmWriteToken(ctx, 'plan')
      if (!token) return { ok: false, error: 'write_failed' }
      const { data, error } = await ctx.m.db.rpc('ops_helm_draft_plan', {
        p_org: ctx.m.orgId,
        p_title: p.title,
        p_steps: p.steps,
        p_token: token,
      })
      if (error) return { ok: false, error: dbErrorCode(error) }
      const out = (data ?? {}) as Row
      if (typeof out.error === 'string') return { ok: false, error: out.error }
      const id = s(out.plan_id)
      if (!id) return { ok: false, error: 'write_failed' }
      return { ok: true, ref: { table: 'plans', id, wrote }, result: { plan_id: id } }
    },
  },
  {
    id: 'records.draft_document',
    risk: 'draft',
    module: 'records',
    about: 'a draft document with its first text version',
    params: {
      title: { t: 'str', max: 300, req: true },
      text: { t: 'text', max: 100_000, req: true },
      kind: { t: 'str', max: 60 },
      folder_path: { t: 'str', max: 500, about: 'starts with /' },
    },
    describe: (p) => ({
      en: `Draft the document "${q(p.title)}"`,
      fr: `Rédiger le document « ${q(p.title)} »`,
    }),
    run: (ctx, p) => draftDocument(ctx, p),
  },
  {
    id: 'records.draft_knowledge',
    risk: 'draft',
    module: 'records',
    about: 'a draft knowledge entry (an SOP, a reference or a note)',
    params: {
      title: { t: 'str', max: 300, req: true },
      kind: { t: 'enum', of: ['sop', 'reference', 'note'] },
      body_en: { t: 'text', max: 20_000 },
      body_fr: { t: 'text', max: 20_000 },
    },
    describe: (p) => ({
      en: `Draft the knowledge entry "${q(p.title)}"`,
      fr: `Rédiger la fiche « ${q(p.title)} »`,
    }),
    run: async (ctx, p) => {
      if (!p.body_en && !p.body_fr) return { ok: false, error: 'bad_params' }
      const wrote = {
        title: p.title,
        kind: p.kind ?? 'note',
        body_en: p.body_en ?? '',
        body_fr: p.body_fr ?? '',
        status: 'draft',
      }
      const id = await insertOne(ctx, 'knowledge_entries', wrote)
      if (typeof id !== 'string') return { ok: false, error: id.error }
      return { ok: true, ref: { table: 'knowledge_entries', id, wrote }, result: { entry_id: id } }
    },
  },
  {
    id: 'memory.propose',
    risk: 'draft',
    module: null,
    about:
      'a durable fact to remember, kept only once a person confirms it (scope "mine", or "org" for everyone)',
    params: {
      kind: { t: 'enum', of: ['preference', 'fact', 'process', 'party'], req: true },
      key: { t: 'str', max: 200, req: true },
      value: { t: 'text', max: 4000, req: true },
      scope: { t: 'enum', of: ['mine', 'org'] },
    },
    describe: (p) => ({
      en: `Remember "${q(p.key)}" (to confirm)`,
      fr: `Retenir « ${q(p.key)} » (à confirmer)`,
    }),
    run: (ctx, p) => proposeMemory(ctx, p),
  },

  /* ── commit: a confirm card; runs only on confirm-proposal ── */
  {
    id: 'tasks.create',
    risk: 'commit',
    module: 'work',
    about: 'create a task',
    params: {
      title: { t: 'str', max: 300, req: true },
      due_at: { t: 'instant' },
      priority: { t: 'enum', of: PRIORITIES },
      assignee_member_id: { t: 'uuid', about: 'a member id from the team' },
    },
    describe: (p) => ({
      en: `Create the task "${q(p.title)}"${p.due_at ? `, due ${s(p.due_at).slice(0, 10)}` : ''}`,
      fr: `Créer la tâche « ${q(p.title)} »${
        p.due_at ? `, échéance le ${s(p.due_at).slice(0, 10)}` : ''
      }`,
    }),
    run: async (ctx, p) => {
      const id = await insertOne(ctx, 'tasks', {
        title: p.title,
        due_at: p.due_at ?? null,
        priority: p.priority ?? 'normal',
        assignee_member_id: p.assignee_member_id ?? null,
        status: 'open',
      })
      return typeof id === 'string' ? { ok: true, result: { task_id: id } } : { ok: false, ...id }
    },
  },
  {
    id: 'tasks.set_status',
    risk: 'commit',
    module: 'work',
    about: "move a task's status (done and cancelled are final)",
    params: {
      task_id: { t: 'uuid', req: true },
      status: { t: 'enum', of: TASK_STATUSES, req: true },
    },
    describe: (p) => ({
      en: `Mark the task ${s(p.status).replace('_', ' ')}`,
      fr: `Passer la tâche à « ${frStatus(s(p.status))} »`,
    }),
    run: (ctx, p) =>
      updateOne(ctx, 'tasks', s(p.task_id), { status: p.status }, undefined, (row) =>
        s(row.status) === s(p.status)),
  },
  {
    id: 'relationships.add_company',
    risk: 'commit',
    module: 'relationships',
    about: 'add a company',
    params: {
      name: { t: 'str', max: 200, req: true },
      domain: { t: 'str', max: 253 },
      kind: { t: 'enum', of: ['prospect', 'customer', 'partner', 'vendor'] },
    },
    describe: (p) => ({
      en: `Add the company "${q(p.name)}"`,
      fr: `Ajouter l'entreprise « ${q(p.name)} »`,
    }),
    run: async (ctx, p) => {
      const id = await insertOne(ctx, 'crm_companies', {
        name: p.name,
        domain: p.domain ?? '',
        kind: p.kind ?? 'prospect',
      })
      return typeof id === 'string'
        ? { ok: true, result: { company_id: id } }
        : { ok: false, ...id }
    },
  },
  {
    id: 'relationships.add_contact',
    risk: 'commit',
    module: 'relationships',
    about: 'add a contact (kept once per identity: email, else name and company)',
    params: {
      name: { t: 'str', max: 200, req: true },
      email: { t: 'email' },
      phone: { t: 'str', max: 40 },
      title: { t: 'str', max: 200 },
      company_id: { t: 'uuid' },
    },
    describe: (p) => ({
      en: `Add the contact "${q(p.name)}"`,
      fr: `Ajouter le contact « ${q(p.name)} »`,
    }),
    run: async (ctx, p) => {
      const key = dedupeKey(s(p.name), s(p.email), p.company_id ? s(p.company_id) : null)
      const { data: same } = await ctx.m.db.from('crm_contacts').select('id').eq(
        'organization_id',
        ctx.m.orgId,
      ).eq('dedupe_key', key).is('merged_into_id', null).limit(1)
      const found = ((same ?? []) as Row[])[0]
      if (found) return { ok: true, result: { contact_id: s(found.id), already: true } }
      const id = await insertOne(ctx, 'crm_contacts', {
        name: p.name,
        email: p.email ?? '',
        phone: p.phone ?? '',
        title: p.title ?? '',
        company_id: p.company_id ?? null,
        dedupe_key: key,
      })
      return typeof id === 'string'
        ? { ok: true, result: { contact_id: id } }
        : { ok: false, ...id }
    },
  },
  {
    id: 'relationships.log_activity',
    risk: 'commit',
    module: 'relationships',
    about: 'log a note, call, meeting or email that happened',
    params: {
      kind: { t: 'enum', of: ['note', 'call', 'meeting', 'email'], req: true },
      body_en: { t: 'text', max: 8000 },
      body_fr: { t: 'text', max: 8000 },
      contact_id: { t: 'uuid' },
      company_id: { t: 'uuid' },
      opportunity_id: { t: 'uuid' },
      occurred_at: { t: 'instant' },
    },
    describe: (p) => ({
      en: `Log a ${s(p.kind)} in the activity log`,
      fr: `Consigner ${frKind(s(p.kind))} au journal d'activité`,
    }),
    run: async (ctx, p) => {
      if (!p.body_en && !p.body_fr) return { ok: false, error: 'bad_params' }
      const id = await insertOne(ctx, 'crm_activities', {
        kind: p.kind,
        body_en: p.body_en ?? '',
        body_fr: p.body_fr ?? '',
        contact_id: p.contact_id ?? null,
        company_id: p.company_id ?? null,
        opportunity_id: p.opportunity_id ?? null,
        occurred_at: p.occurred_at ?? ctx.now.toISOString(),
      })
      return typeof id === 'string'
        ? { ok: true, result: { activity_id: id } }
        : { ok: false, ...id }
    },
  },
  {
    id: 'relationships.move_opportunity',
    risk: 'commit',
    module: 'relationships',
    about: "move an opportunity's stage (won and lost are final; lost takes a reason)",
    params: {
      opportunity_id: { t: 'uuid', req: true },
      stage: { t: 'enum', of: ['lead', 'qualified', 'proposal', 'won', 'lost'], req: true },
      lost_reason: { t: 'str', max: 500 },
    },
    describe: (p) => ({
      en: `Move the opportunity to ${s(p.stage)}`,
      fr: `Passer l'occasion à l'étape « ${frStage(s(p.stage))} »`,
    }),
    run: (ctx, p) => {
      const closing = p.stage === 'won' || p.stage === 'lost'
      return updateOne(ctx, 'crm_opportunities', s(p.opportunity_id), {
        stage: p.stage,
        closed_at: closing ? ctx.now.toISOString() : null,
        lost_reason: p.stage === 'lost' ? (p.lost_reason ?? '') : null,
      }, (row) => (['won', 'lost'].includes(s(row.stage)) ? 'terminal_stage' : null), (row) =>
        s(row.stage) === s(p.stage) &&
        (p.stage !== 'lost' || s(row.lost_reason) === s(p.lost_reason ?? '')))
    },
  },
  {
    id: 'comms.log',
    risk: 'commit',
    module: 'relationships',
    about: 'record correspondence that already happened (the member attests it by confirming)',
    params: {
      direction: { t: 'enum', of: ['inbound', 'outbound'], req: true },
      channel: { t: 'enum', of: CHANNELS },
      counterparty: { t: 'str', max: 300, req: true },
      summary_en: { t: 'text', max: 4000 },
      summary_fr: { t: 'text', max: 4000 },
      occurred_at: { t: 'instant' },
    },
    describe: (p) => ({
      en: `Record ${p.direction === 'inbound' ? 'correspondence from' : 'correspondence to'} ${
        q(p.counterparty)
      }`,
      fr: `Consigner la correspondance ${p.direction === 'inbound' ? 'de' : 'à'} ${
        q(p.counterparty)
      }`,
    }),
    run: async (ctx, p) => {
      const id = await insertOne(ctx, 'comms_log', {
        direction: p.direction,
        channel: p.channel ?? 'email',
        counterparty: p.counterparty,
        summary_en: p.summary_en ?? '',
        summary_fr: p.summary_fr ?? '',
        occurred_at: p.occurred_at ?? ctx.now.toISOString(),
      })
      return typeof id === 'string' ? { ok: true, result: { log_id: id } } : { ok: false, ...id }
    },
  },
  {
    id: 'work.request_approval',
    risk: 'commit',
    module: 'work',
    about: 'ask for an approval of a record (a manager decides it, never Helm)',
    params: {
      subject_type: { t: 'enum', of: SUBJECTS, req: true },
      subject_id: { t: 'uuid', req: true },
      note: { t: 'text', max: 2000 },
    },
    describe: (p) => ({
      en: `Request an approval (${s(p.subject_type).replace(/_/g, ' ')})`,
      fr: `Demander une approbation (${s(p.subject_type).replace(/_/g, ' ')})`,
    }),
    run: async (ctx, p) => {
      const id = await insertOne(ctx, 'approvals', {
        subject_type: p.subject_type,
        subject_id: p.subject_id,
        note: p.note ?? '',
        status: 'pending',
      })
      return typeof id === 'string'
        ? { ok: true, result: { approval_id: id } }
        : { ok: false, ...id }
    },
  },
  {
    id: 'work.start_workflow',
    risk: 'commit',
    module: 'work',
    about: 'fire an active workflow by hand (each step becomes an open task)',
    params: {
      workflow_id: { t: 'uuid', req: true },
      subject_type: { t: 'enum', of: LINKABLE },
      subject_id: { t: 'uuid' },
    },
    describe: () => ({ en: 'Start the workflow', fr: 'Lancer le flux de travail' }),
    run: async (ctx, p) => {
      if (ctx.recovering && ctx.executionId) {
        const { data: existing } = await ctx.m.db.from('workflow_runs').select(
          'id, workflow_id, subject_type, subject_id',
        ).eq(
          'id',
          ctx.executionId,
        ).eq('organization_id', ctx.m.orgId).maybeSingle()
        if (existing && s((existing as Row).workflow_id) === s(p.workflow_id) &&
          s((existing as Row).subject_type ?? '') === s(p.subject_type ?? '') &&
          s((existing as Row).subject_id ?? '') === s(p.subject_id ?? '')) {
          return { ok: true, result: { workflow_run_id: ctx.executionId } }
        }
      }
      const { data, error } = await ctx.m.db.rpc('ops_start_workflow', {
        p_workflow: p.workflow_id,
        p_subject_type: p.subject_type ?? null,
        p_subject_id: p.subject_id ?? null,
        p_run_id: ctx.executionId ?? null,
      })
      if (error) return { ok: false, error: 'write_failed' }
      const v = (data ?? {}) as Row
      return typeof v.id === 'string'
        ? { ok: true, result: { workflow_run_id: v.id } }
        : { ok: false, error: s(v.error) || 'write_failed' }
    },
  },
  {
    id: 'work.activate_plan',
    risk: 'commit',
    module: 'work',
    about: 'activate a draft or proposed plan: each step becomes a task, dated by its offset',
    params: { plan_id: { t: 'uuid', req: true } },
    describe: () => ({ en: 'Activate the plan', fr: 'Activer le plan' }),
    run: (ctx, p) => activatePlan(ctx, s(p.plan_id)),
  },
  {
    id: 'finance.log_decision',
    risk: 'commit',
    module: 'finance',
    about: 'add an entry to the decision journal, in the member’s words',
    params: {
      entity_id: { t: 'uuid' },
      deal_id: { t: 'uuid' },
      title: { t: 'str', max: 300, req: true },
      body_en: { t: 'text', max: 8000 },
      body_fr: { t: 'text', max: 8000 },
      decided_at: { t: 'day' },
    },
    describe: (p) => ({
      en: `Log the decision "${q(p.title)}"`,
      fr: `Consigner la décision « ${q(p.title)} »`,
    }),
    run: async (ctx, p) => {
      const id = await insertOne(ctx, 'finance_decisions', {
        entity_id: p.entity_id ?? null,
        deal_id: p.deal_id ?? null,
        title: p.title,
        body_en: p.body_en ?? '',
        body_fr: p.body_fr ?? '',
        decided_at: p.decided_at ?? ctx.now.toISOString().slice(0, 10),
      })
      return typeof id === 'string'
        ? { ok: true, result: { decision_id: id } }
        : { ok: false, ...id }
    },
  },
  {
    id: 'finance.move_deal',
    risk: 'commit',
    module: 'finance',
    about: "move a deal's stage (closed and passed are final)",
    params: {
      deal_id: { t: 'uuid', req: true },
      stage: {
        t: 'enum',
        of: ['sourcing', 'diligence', 'negotiation', 'agreement', 'closed', 'passed'],
        req: true,
      },
    },
    describe: (p) => ({
      en: `Move the deal to ${s(p.stage)}`,
      fr: `Passer l'opération à l'étape « ${s(p.stage)} »`,
    }),
    run: (ctx, p) =>
      updateOne(
        ctx,
        'finance_deals',
        s(p.deal_id),
        { stage: p.stage },
        (row) => (['closed', 'passed'].includes(s(row.stage)) ? 'terminal_stage' : null),
        (row) => s(row.stage) === s(p.stage),
      ),
  },
  {
    id: 'governance.record_filed',
    risk: 'commit',
    module: 'governance',
    about: "record that a filing was filed (the member's record, not a certification)",
    params: { filing_id: { t: 'uuid', req: true }, filed_at: { t: 'day' } },
    describe: (p) => ({
      en: `Record the filing as filed${p.filed_at ? ` on ${s(p.filed_at)}` : ''}`,
      fr: `Consigner la déclaration comme déposée${p.filed_at ? ` le ${s(p.filed_at)}` : ''}`,
    }),
    run: (ctx, p) =>
      updateOne(ctx, 'gov_filings', s(p.filing_id), {
        status: 'filed',
        filed_at: p.filed_at ?? ctx.now.toISOString().slice(0, 10),
      }, undefined, (row) =>
        s(row.status) === 'filed' &&
        s(row.filed_at).slice(0, 10) === s(p.filed_at ?? ctx.now.toISOString().slice(0, 10))),
  },
  {
    id: 'team.invite',
    risk: 'commit',
    module: null,
    governing: true,
    about: 'invite a person by email (nothing is sent: the app hands it to the inviter’s mail)',
    params: {
      email: { t: 'email', req: true },
      role: {
        t: 'enum',
        of: ['admin', 'manager', 'professional', 'member', 'consultant', 'viewer'],
        req: true,
      },
      modules: { t: 'str', max: 100, about: 'a consultant’s modules, comma-separated' },
    },
    describe: (p) => ({
      en: `Invite ${s(p.email)} as ${s(p.role)}`,
      fr: `Inviter ${s(p.email)} (${s(p.role)})`,
    }),
    run: async (ctx, p) => {
      const modules = s(p.modules).split(',').map((x) => x.trim()).filter((x) => x !== '')
      const existingInvite = async () => {
        const { data } = await ctx.m.db.from('org_invites').select('id, role, granted_modules')
          .eq('organization_id', ctx.m.orgId)
          .eq('email', s(p.email).trim().toLowerCase())
          .is('accepted_at', null)
          .gt('expires_at', ctx.now.toISOString())
          .maybeSingle()
        if (!data) return null
        const row = data as Row
        const rowModules = Array.isArray(row.granted_modules) ? row.granted_modules.map(String) : []
        const sameModules = rowModules.length === modules.length &&
          rowModules.every((x) => modules.includes(x))
        return s(row.role) === s(p.role) && sameModules ? s(row.id) : null
      }
      if (ctx.recovering) {
        const existing = await existingInvite()
        if (existing) return { ok: true, result: { invite_id: existing, email: p.email } }
      }
      const { data, error } = await ctx.m.db.rpc('ops_invite', {
        p_org: ctx.m.orgId,
        p_email: p.email,
        p_role: p.role,
        p_modules: modules,
        p_access_expires_at: null,
      })
      if (error) return { ok: false, error: 'write_failed' }
      const v = (data ?? {}) as Row
      if (typeof v.id === 'string') return { ok: true, result: { invite_id: v.id, email: p.email } }
      if (ctx.recovering && s(v.error) === 'already_invited') {
        const existing = await existingInvite()
        if (existing) return { ok: true, result: { invite_id: existing, email: p.email } }
      }
      return { ok: false, error: s(v.error) || 'write_failed' }
    },
  },
]

function frStatus(v: string): string {
  return {
    open: 'ouverte',
    in_progress: 'en cours',
    blocked: 'bloquée',
    done: 'terminée',
    cancelled: 'annulée',
  }[v] ?? v
}
function frStage(v: string): string {
  return {
    lead: 'piste',
    qualified: 'qualifiée',
    proposal: 'proposition',
    won: 'gagnée',
    lost: 'perdue',
  }[
    v
  ] ?? v
}
function frKind(v: string): string {
  return {
    note: 'une note',
    call: 'un appel',
    meeting: 'une rencontre',
    email: 'un courriel',
  }[v] ??
    v
}

async function draftDocument(ctx: ToolCtx, p: Params): Promise<ToolResult> {
  const folder = s(p.folder_path) || '/'
  if (!folder.startsWith('/')) return { ok: false, error: 'bad_params' }
  const text = s(p.text)
  if (new TextEncoder().encode(text).length > 1_048_576) return { ok: false, error: 'too_long' }
  const wrote = { title: p.title, folder_path: folder, kind: s(p.kind) || 'other', status: 'draft' }
  const token = await helmWriteToken(ctx, 'document')
  if (!token) return { ok: false, error: 'write_failed' }
  const { data, error } = await ctx.m.db.rpc('ops_helm_draft_document', {
    p_org: ctx.m.orgId,
    p_title: p.title,
    p_text: text,
    p_kind: s(p.kind) || 'other',
    p_folder_path: folder,
    p_token: token,
  })
  if (error) return { ok: false, error: dbErrorCode(error) }
  const out = (data ?? {}) as Row
  if (typeof out.error === 'string') return { ok: false, error: out.error }
  const id = s(out.document_id)
  const version = s(out.version_id)
  if (!id || !version) return { ok: false, error: 'write_failed' }
  return {
    ok: true,
    ref: { table: 'documents', id, wrote },
    result: { document_id: id, version_id: version },
  }
}

/** Helm's memories are filed by the server (members file only typed ones,
    0002's policy) as drafts: `confirmed_at` stays null until a person sets
    it. An org-wide one is reviewed by a manager or above. */
async function proposeMemory(ctx: ToolCtx, p: Params): Promise<ToolResult> {
  const orgWide = p.scope === 'org'
  const wrote = { kind: p.kind, key: p.key, value: p.value, source: 'helm' }
  const { data: same } = await ctx.admin.from('helm_memories').select('id, key, member_id').eq(
    'organization_id',
    ctx.m.orgId,
  ).eq('kind', s(p.kind))
  const scope = orgWide ? null : ctx.m.memberId
  const known = ((same ?? []) as Row[]).some((r) =>
    (r.member_id ?? null) === scope &&
    s(r.key).trim().toLowerCase() === s(p.key).trim().toLowerCase()
  )
  if (known) return { ok: false, error: 'already_known' }
  const { data, error } = await ctx.admin.from('helm_memories').insert({
    organization_id: ctx.m.orgId,
    member_id: orgWide ? null : ctx.m.memberId,
    ...wrote,
    confirmed_at: null,
  }).select('id').single()
  if (error || !data) return { ok: false, error: dbErrorCode(error) }
  const id = String((data as Row).id)
  return { ok: true, ref: { table: 'helm_memories', id, wrote }, result: { memory_id: id } }
}

/** Activating a plan materializes each step into an open task (MODULES.md,
    the plan→tasks bridge): dated `offset_days` after today, assigned to the
    step's default assignee, sourced to the step. */
async function activatePlan(ctx: ToolCtx, planId: string): Promise<ToolResult> {
  const { data: plan } = await ctx.m.db.from('plans').select('id, status').eq('id', planId).eq(
    'organization_id',
    ctx.m.orgId,
  ).maybeSingle()
  if (!plan) return { ok: false, error: 'not_found' }
  if (!['draft', 'proposed'].includes(s((plan as Row).status)) &&
    !(ctx.recovering && s((plan as Row).status) === 'active')) {
    return { ok: false, error: 'not_activatable' }
  }
  const { data: steps, error: se } = await ctx.m.db.from('plan_steps').select(
    'id, position, title, offset_days, default_assignee_member_id',
  ).eq('plan_id', planId).order('position')
  if (se) return { ok: false, error: 'read_failed' }
  const list = (steps ?? []) as Row[]
  if (list.length === 0) return { ok: false, error: 'no_steps' }
  // The database trigger derives the tasks in the same transaction as the
  // activation (0011): no active plan can be left without its steps' tasks.
  const moved = await updateOne(ctx, 'plans', planId, {
    status: 'active',
    activated_at: ctx.now.toISOString(),
    activation_start: ctx.now.toISOString().slice(0, 10),
  }, undefined, (row) => s(row.status) === 'active')
  if (!moved.ok) return moved
  return { ok: true, result: { plan_id: planId, tasks: list.length } }
}

export const TOOL_BY_ID = new Map(TOOLS.map((t) => [t.id, t]))

/** The member's reach on the tool's module. */
function reaches(m: Member, t: Tool): boolean {
  if (t.module === null) return true
  if (t.module === 'entities') return canReach(m, 'finance') || canReach(m, 'governance')
  return canReach(m, t.module)
}

function writes(m: Member, t: Tool): boolean {
  if (t.module === null) return m.role !== 'viewer'
  if (t.module === 'entities') return canWrite(m, 'finance') || canWrite(m, 'governance')
  return canWrite(m, t.module)
}

/** The tools this member's Helm is told of (HELM.md, Permission tiers):
    viewer, read only; member, professional and manager, read, draft and
    commit within their role's floors; owner and admin, all of it, the
    member-administering tools included; a consultant, read and draft in
    the granted modules. */
export function toolsFor(m: Member): Tool[] {
  const tier = tierOf(m.role)
  return TOOLS.filter((t) => {
    if (!reaches(m, t)) return false
    if (t.risk === 'read') return true
    if (tier === 'viewer') return false
    if (!writes(m, t)) return false
    if (t.risk === 'draft') return true
    if (tier === 'consultant') return false
    if (t.governing) return tier === 'governing'
    return RANK[m.role] >= RANK.member
  })
}

export function allowedTool(m: Member, id: string): Tool | null {
  return toolsFor(m).find((t) => t.id === id) ?? null
}

export type Checked = { ok: true; tool: Tool; params: Params } | {
  ok: false
  error: 'unknown_tool' | 'not_in_tier' | 'bad_params'
  detail?: string
}

/** The gate, before anything runs: a registered tool, in the member's
    tier, with declared params only. */
/** The ADR-0034 action kind a tool belongs to. Shared organization records
    are `record` even when the change is small; finance mutations are `money`;
    drafting artifacts are `draft`. */
export function actionKindOf(tool: Tool): ActionKind {
  if (tool.risk === 'read') return 'read'
  if (tool.risk === 'draft') return 'draft'
  if (tool.module === 'finance') return 'money'
  return 'record'
}

export function gate(m: Member, toolId: unknown, raw: unknown): Checked {
  const tool = typeof toolId === 'string' ? TOOL_BY_ID.get(toolId) : undefined
  if (!tool) return { ok: false, error: 'unknown_tool' }
  if (!allowedTool(m, tool.id)) return { ok: false, error: 'not_in_tier' }
  const v = validateParams(tool.params, raw)
  if (!v.ok) return { ok: false, error: 'bad_params', detail: v.key }
  return { ok: true, tool, params: v.params }
}

export function summaryOf(tool: Tool, p: Params, lang: Lang): string {
  return tool.describe(p)[lang]
}
