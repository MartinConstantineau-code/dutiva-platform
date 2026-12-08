/* What Helm reads of the organization on `dutiva` (HELM.md, Grounding): the
   records the member can reach, loaded on their own client (RLS) and
   filtered on the request's organization too, only for the modules their
   role reaches (a consultant's granted ones). Nothing crosses
   organizations. Emails and phone numbers stay out of the standing context;
   a read tool returns them when a draft needs an address.

   `text` is the block the prompt carries; `named` are the records a reply
   may cite (chat_sources); every number in `text` is grounding the claim
   check accepts. */

import type { Member } from '../_shared/auth.ts'
import type { Lang } from '../_shared/http.ts'
import { canReach, type Module } from '../_shared/reach.ts'

type Row = Record<string, unknown>
const CAP = 15
const str = (v: unknown) => (typeof v === 'string' ? v : v == null ? '' : String(v))
const pick = (lang: Lang, en: unknown, fr: unknown) =>
  lang === 'fr' ? str(fr) || str(en) : str(en) || str(fr)
const day = (v: unknown) => str(v).slice(0, 10)

export interface Named {
  table: string
  id: string
  label: string
}

export interface OrgContext {
  orgName: string
  text: string
  named: Named[]
  memories: string[]
  modules: Module[]
}

interface Listed {
  rows: Row[]
  total: number
}

async function list(
  m: Member,
  table: string,
  cols: string,
  // deno-lint-ignore no-explicit-any
  shape: (q: any) => any = (q) => q,
  limit = CAP,
): Promise<Listed> {
  const q = m.db.from(table).select(cols, { count: 'exact' }).eq('organization_id', m.orgId)
  const { data, error, count } = await shape(q).order('created_at', { ascending: false }).limit(
    limit,
  )
  if (error) throw new Error(`read_failed:${table}`)
  const rows = (data ?? []) as Row[]
  return { rows, total: typeof count === 'number' ? count : rows.length }
}

const lines = (items: string[]) =>
  items.length === 0 ? '  (none)' : items.map((i) => `  - ${i}`).join('\n')
const head = (label: string, l: Listed) =>
  `${label} (${l.total}${l.total > l.rows.length ? `, newest ${l.rows.length} shown` : ''}):`

/** Throws `read_failed:<table>` on a failed read: a failed read is an error,
    never a silent empty list (AGENTS.md 8). */
export async function loadContext(m: Member, lang: Lang, now: Date): Promise<OrgContext> {
  const modules = (['relationships', 'work', 'records', 'finance', 'governance'] as Module[])
    .filter((x) => canReach(m, x))
  const has = (x: Module) => modules.includes(x)
  const named: Named[] = []
  const name = (table: string, id: unknown, label: string) => {
    if (label.trim().length >= 4) named.push({ table, id: str(id), label: label.trim() })
  }
  const out: string[] = []

  const { data: org } = await m.db.from('organizations').select('name').eq('id', m.orgId)
    .maybeSingle()
  const orgName = str((org as Row | null)?.name) || 'the organization'

  const [team, memories] = await Promise.all([
    m.db.rpc('ops_team', { p_org: m.orgId }),
    m.db.from('helm_memories').select('kind, key, value, member_id').eq('organization_id', m.orgId)
      .not('confirmed_at', 'is', null).order('updated_at', { ascending: false }).limit(30),
  ])
  const teamRows = (Array.isArray(team.data) ? team.data : []) as Row[]
  out.push(
    `Team (${teamRows.length}):`,
    lines(
      teamRows.slice(0, 30).map((t) =>
        `[member ${str(t.member_id)}] ${str(t.display_name) || 'unnamed'} — ${str(t.role)}${
          str(t.member_id) === m.memberId ? ' (the person you are talking with)' : ''
        }`
      ),
    ),
  )

  if (has('relationships')) {
    const [companies, opps, drafts] = await Promise.all([
      list(m, 'crm_companies', 'id, name, kind'),
      list(
        m,
        'crm_opportunities',
        'id, title, stage, value::text, currency, expected_close',
        (q) => q.not('stage', 'in', '(won,lost)'),
      ),
      list(m, 'comms_drafts', 'id, subject, status', (q) => q.in('status', ['draft', 'approved'])),
    ])
    companies.rows.forEach((c) => name('crm_companies', c.id, str(c.name)))
    opps.rows.forEach((o) => name('crm_opportunities', o.id, str(o.title)))
    out.push(
      head('Companies', companies),
      lines(companies.rows.map((c) => `[${str(c.id)}] ${str(c.name)} — ${str(c.kind)}`)),
      head('Open opportunities', opps),
      lines(
        opps.rows.map((o) =>
          `[${str(o.id)}] ${str(o.title)} — ${str(o.stage)}${
            o.value != null ? `, ${str(o.value)} ${str(o.currency)}` : ''
          }${o.expected_close ? `, expected ${day(o.expected_close)}` : ''}`
        ),
      ),
      head('Correspondence drafts waiting', drafts),
      lines(
        drafts.rows.map((d) =>
          `[${str(d.id)}] ${str(d.subject) || '(no subject)'} — ${str(d.status)}`
        ),
      ),
    )
  }
  if (has('work')) {
    const nowIso = now.toISOString()
    const [tasks, approvals, plans, workflows] = await Promise.all([
      list(
        m,
        'tasks',
        'id, title, status, priority, due_at, assignee_member_id',
        (q) => q.in('status', ['open', 'in_progress', 'blocked']),
        25,
      ),
      list(
        m,
        'approvals',
        'id, subject_type, created_at, requested_by_member_id',
        (q) => q.eq('status', 'pending'),
      ),
      list(m, 'plans', 'id, title, status', (q) => q.in('status', ['draft', 'proposed', 'active'])),
      list(m, 'workflows', 'id, title, active'),
    ])
    tasks.rows.forEach((t) => name('tasks', t.id, str(t.title)))
    plans.rows.forEach((p) => name('plans', p.id, str(p.title)))
    workflows.rows.forEach((w) => name('workflows', w.id, str(w.title)))
    out.push(
      head('Open tasks', tasks),
      lines(
        tasks.rows.map((t) =>
          `[${str(t.id)}] ${str(t.title)} — ${str(t.status)}, ${str(t.priority)}${
            t.due_at ? `, due ${day(t.due_at)}${str(t.due_at) < nowIso ? ' (overdue)' : ''}` : ''
          }${str(t.assignee_member_id) === m.memberId ? ', assigned to the person' : ''}`
        ),
      ),
      head('Pending approvals', approvals),
      lines(
        approvals.rows.map((a) =>
          `[${str(a.id)}] ${str(a.subject_type)} — waiting since ${day(a.created_at)}`
        ),
      ),
      head('Plans', plans),
      lines(plans.rows.map((p) => `[${str(p.id)}] ${str(p.title)} — ${str(p.status)}`)),
      head('Workflows', workflows),
      lines(
        workflows.rows.map((w) => `[${str(w.id)}] ${str(w.title)}${w.active ? '' : ' (paused)'}`),
      ),
    )
  }
  if (has('records')) {
    const [docs, knowledge] = await Promise.all([
      list(m, 'documents', 'id, title, status, folder_path'),
      list(
        m,
        'knowledge_entries',
        'id, title, kind, body_en, body_fr, reviewed_at',
        (q) => q.eq('status', 'active'),
        10,
      ),
    ])
    docs.rows.forEach((d) => name('documents', d.id, str(d.title)))
    knowledge.rows.forEach((k) => name('knowledge_entries', k.id, str(k.title)))
    out.push(
      head('Documents', docs),
      lines(
        docs.rows.map((d) =>
          `[${str(d.id)}] ${str(d.title)} — ${str(d.status)}, ${str(d.folder_path)}`
        ),
      ),
      head("Knowledge entries (the organization's own SOPs; cite them by title)", knowledge),
      lines(
        knowledge.rows.map((k) =>
          `[${str(k.id)}] "${str(k.title)}" (${str(k.kind)}${
            k.reviewed_at ? `, reviewed ${day(k.reviewed_at)}` : ', never reviewed'
          }): ${pick(lang, k.body_en, k.body_fr).slice(0, 600)}`
        ),
      ),
    )
  }
  if (has('finance') || has('governance')) {
    const entities = await list(m, 'finance_entities', 'id, legal_name, legal_form, jurisdiction')
    entities.rows.forEach((e) => name('finance_entities', e.id, str(e.legal_name)))
    out.push(
      head('Entities', entities),
      lines(
        entities.rows.map((e) =>
          `[${str(e.id)}] ${str(e.legal_name)} — ${str(e.legal_form)}${
            e.jurisdiction ? `, ${str(e.jurisdiction)}` : ''
          }`
        ),
      ),
    )
  }
  if (has('finance')) {
    const [deals, commitments] = await Promise.all([
      list(
        m,
        'finance_deals',
        'id, title, stage, value::text, currency, target_date',
        (q) => q.not('stage', 'in', '(closed,passed)'),
      ),
      list(m, 'finance_commitments', 'id, committed::text, called::text, currency, next_call_date'),
    ])
    deals.rows.forEach((d) => name('finance_deals', d.id, str(d.title)))
    out.push(
      head('Open deals', deals),
      lines(
        deals.rows.map((d) =>
          `[${str(d.id)}] ${str(d.title)} — ${str(d.stage)}${
            d.value != null ? `, ${str(d.value)} ${str(d.currency)}` : ''
          }`
        ),
      ),
      head('Commitments', commitments),
      lines(
        commitments.rows.map((c) =>
          `[${str(c.id)}] committed ${str(c.committed)} ${str(c.currency)}, called ${
            str(c.called)
          }${c.next_call_date ? `, next call ${day(c.next_call_date)}` : ''}`
        ),
      ),
    )
  }
  if (has('governance')) {
    const filings = await list(
      m,
      'gov_filings',
      'id, kind, jurisdiction, due_at, status',
      (q) => q.neq('status', 'filed'),
    )
    out.push(
      head('Filings not yet recorded as filed', filings),
      lines(
        filings.rows.map((f) =>
          `[${str(f.id)}] ${str(f.kind)}${
            f.jurisdiction ? ` (${str(f.jurisdiction)})` : ''
          } — due ${day(f.due_at)}, ${str(f.status)}`
        ),
      ),
    )
  }

  const mems = ((memories.data ?? []) as Row[]).filter((x) =>
    x.member_id == null || x.member_id === m.memberId
  ).map((x) => `${str(x.key)}: ${str(x.value)}`)
  return { orgName, text: out.join('\n'), named, memories: mems, modules }
}

/** The records a reply names by their label (at most eight). */
export function citedRecords(named: Named[], reply: string): Named[] {
  const seen = new Set<string>()
  const out: Named[] = []
  const low = reply.toLowerCase()
  for (const n of named) {
    if (seen.has(n.id) || !low.includes(n.label.toLowerCase())) continue
    seen.add(n.id)
    out.push(n)
    if (out.length === 8) break
  }
  return out
}
