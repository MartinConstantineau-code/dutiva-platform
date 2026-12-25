/* An in-memory stand-in for the supabase-js client, covering exactly the
   query surface the Ops functions use (from/select/insert/update/delete,
   eq/neq/is/in/ilike/not/lt/lte/gt/gte, order, limit, range, single, maybeSingle,
   count, rpc, auth.getUser, auth.admin.getUserById/deleteUser, storage list/remove,
   listBuckets). Press's fake, with one addition: every client knows whose
   it is (`userDb(token)` is a view stamped with the token, `admin` has
   none), and every write records it, so a test can assert that a module
   write ran on the member's own client (under RLS) and that only the
   server's own tables were written with the service role. No RLS: the
   handlers' own filters are what it sees. Test code only. */

import type { Db, Deps, FetchImpl } from '../deps.ts'

export type Row = Record<string, unknown>
type Err = { code?: string; message: string } | null
type Result = { data: unknown; error: Err; count?: number | null }

export interface Unique {
  cols: string[]
  where?: (r: Row) => boolean
}

export interface Write {
  table: string
  op: 'insert' | 'update' | 'delete'
  rows: Row[]
  values?: Row
  /** The token of the client that wrote, null for the service role. */
  as: string | null
}

export type RpcHandler = (args: Record<string, unknown>, as: string | null) => unknown

const eqv = (a: unknown, b: unknown) => String(a ?? '\u0000null') === String(b ?? '\u0000null')

export class FakeDb {
  tables: Record<string, Row[]> = {}
  uniques: Record<string, Unique[]> = {}
  checks: Record<string, (r: Row, old: Row | null) => Err> = {}
  defaults: Record<string, Row> = {}
  rpcs: Record<string, RpcHandler> = {}
  users: Record<string, { id: string; email: string }> = {}
  writes: Write[] = []
  rpcCalls: { fn: string; args: Record<string, unknown>; as: string | null }[] = []
  deletedUsers: string[] = []
  buckets: Record<string, string[]> = {}
  removedObjects: string[] = []
  storageRemoveCalls = 0
  failStorageRemoveOnCalls = new Set<number>()
  failOn: ((table: string, op: string) => boolean) | null = null

  rows(table: string): Row[] {
    return (this.tables[table] ??= [])
  }

  seed(table: string, ...rows: Row[]): Row[] {
    const out = rows.map((r) => ({
      id: crypto.randomUUID(),
      created_at: new Date().toISOString(),
      ...structuredClone(this.defaults[table] ?? {}),
      ...r,
    }))
    this.rows(table).push(...out)
    return out
  }

  from(table: string, as: string | null = null) {
    return new Query(this, table, as)
  }

  rpc(fn: string, args: Record<string, unknown> = {}, as: string | null = null): Promise<Result> {
    this.rpcCalls.push({ fn, args, as })
    const h = this.rpcs[fn]
    if (!h) return Promise.resolve({ data: null, error: { message: `no rpc ${fn}` } })
    return Promise.resolve()
      .then(() => h(args, as))
      .then((data) => ({ data, error: null }))
      .catch((e) => {
        const message = (e as Error).message
        return {
          data: null,
          error: { code: /^[a-z][a-z0-9_]*$/.test(message) ? 'P0001' : undefined, message },
        }
      })
  }

  auth = {
    getUser: (token: string) => {
      const u = this.users[token]
      return Promise.resolve(
        u
          ? { data: { user: u }, error: null }
          : { data: { user: null }, error: { message: 'bad jwt' } },
      )
    },
    admin: {
      getUserById: (id: string) => {
        const u = Object.values(this.users).find((x) => x.id === id)
        return Promise.resolve({ data: { user: u ?? null }, error: null })
      },
      deleteUser: (id: string) => {
        this.deletedUsers.push(id)
        return Promise.resolve({ data: {}, error: null })
      },
    },
  }

  storage = {
    listBuckets: () =>
      Promise.resolve({ data: Object.keys(this.buckets).map((id) => ({ id })), error: null }),
    from: (bucket: string) => ({
      /* One level under `prefix`: files carry an id, folders none. */
      list: (prefix: string, opts?: { limit?: number; offset?: number }) => {
        const keys = this.buckets[bucket] ?? []
        const under = keys.filter((k) => k.startsWith(`${prefix}/`)).map((k) =>
          k.slice(prefix.length + 1)
        )
        const names = new Map<string, boolean>()
        for (const rest of under) {
          const [head, ...tail] = rest.split('/')
          names.set(head, tail.length === 0 || names.get(head) === true)
        }
        const items = [...names.entries()].sort(([a], [b]) => a.localeCompare(b)).map((
          [name, file],
        ) => ({ name, id: file ? crypto.randomUUID() : null }))
        const off = opts?.offset ?? 0
        return Promise.resolve({
          data: items.slice(off, off + (opts?.limit ?? 100)),
          error: null,
        })
      },
      remove: (keys: string[]) => {
        this.storageRemoveCalls += 1
        if (this.failStorageRemoveOnCalls.has(this.storageRemoveCalls)) {
          return Promise.resolve({ data: null, error: { message: 'storage unavailable' } })
        }
        this.removedObjects.push(...keys.map((k) => `${bucket}/${k}`))
        this.buckets[bucket] = (this.buckets[bucket] ?? []).filter((k) => !keys.includes(k))
        return Promise.resolve({ data: [], error: null })
      },
    }),
  }

  violation(table: string, candidate: Row, old: Row | null, others: Row[]): Err {
    const check = this.checks[table]?.(candidate, old)
    if (check) return check
    for (const u of this.uniques[table] ?? []) {
      if (u.where && !u.where(candidate)) continue
      const key = (r: Row) => u.cols.map((c) => String(r[c] ?? '')).join('\u0001')
      const k = key(candidate)
      if (others.some((o) => o !== candidate && (!u.where || u.where(o)) && key(o) === k)) {
        return { code: '23505', message: `duplicate key on ${table}(${u.cols.join(',')})` }
      }
    }
    return null
  }

  /** The service-role client. */
  asDb(): Db {
    return this.view(null)
  }

  /** A member's client: every query and write it makes is stamped `as`. */
  view(as: string | null): Db {
    return {
      from: (t: string) => this.from(t, as),
      rpc: (fn: string, args?: Record<string, unknown>) => this.rpc(fn, args ?? {}, as),
      auth: this.auth,
      storage: this.storage,
    } as unknown as Db
  }

  writesTo(table: string): Write[] {
    return this.writes.filter((w) => w.table === table)
  }
}

class Query implements PromiseLike<Result> {
  private op: 'select' | 'insert' | 'update' | 'delete' = 'select'
  private filters: ((r: Row) => boolean)[] = []
  private payload: Row[] = []
  private values: Row = {}
  private returning = false
  private counting = false
  private countHead = false
  private orders: { col: string; asc: boolean }[] = []
  private lim: number | null = null
  private off = 0
  private mode: 'many' | 'single' | 'maybe' = 'many'

  constructor(private db: FakeDb, private table: string, private as: string | null) {}

  select(_cols?: string, opts?: { count?: string; head?: boolean }) {
    if (this.op !== 'select') this.returning = true
    if (opts?.count) this.counting = true
    if (opts?.head) this.countHead = true
    return this
  }
  insert(rows: Row | Row[]) {
    this.op = 'insert'
    this.payload = Array.isArray(rows) ? rows : [rows]
    return this
  }
  update(values: Row) {
    this.op = 'update'
    this.values = values
    return this
  }
  delete() {
    this.op = 'delete'
    return this
  }
  eq(c: string, v: unknown) {
    this.filters.push((r) => eqv(r[c], v))
    return this
  }
  neq(c: string, v: unknown) {
    this.filters.push((r) => !eqv(r[c], v))
    return this
  }
  is(c: string, v: unknown) {
    this.filters.push((r) => (v === null ? r[c] === null || r[c] === undefined : r[c] === v))
    return this
  }
  in(c: string, vs: unknown[]) {
    this.filters.push((r) => vs.some((v) => eqv(r[c], v)))
    return this
  }
  /** `%` is any run, `_` one character; case-insensitive. */
  ilike(c: string, pattern: string) {
    const re = new RegExp(
      `^${
        pattern.replace(/\\([\\%_])|([%_])|([.*+?^${}()|[\]\\])/g, (_m, esc, wild, meta) =>
          esc ? `\\${esc}` : wild ? (wild === '%' ? '.*' : '.') : `\\${meta}`)
      }$`,
      'is',
    )
    this.filters.push((r) => re.test(String(r[c] ?? '')))
    return this
  }
  not(c: string, op: string, v: unknown) {
    if (op === 'is' && v === null) {
      this.filters.push((r) => r[c] !== null && r[c] !== undefined)
      return this
    }
    if (op !== 'in') throw new Error(`fake: not.${op}`)
    const vs = String(v).replace(/^\(|\)$/g, '').split(',')
    this.filters.push((r) => !vs.some((x) => eqv(r[c], x)))
    return this
  }
  lt(c: string, v: unknown) {
    this.filters.push((r) => r[c] != null && String(r[c]) < String(v))
    return this
  }
  lte(c: string, v: unknown) {
    this.filters.push((r) => r[c] != null && String(r[c]) <= String(v))
    return this
  }
  gt(c: string, v: unknown) {
    this.filters.push((r) => r[c] != null && String(r[c]) > String(v))
    return this
  }
  gte(c: string, v: unknown) {
    this.filters.push((r) => r[c] != null && String(r[c]) >= String(v))
    return this
  }
  order(col: string, opts?: { ascending?: boolean }) {
    this.orders.push({ col, asc: opts?.ascending ?? true })
    return this
  }
  limit(n: number) {
    this.lim = n
    return this
  }
  range(from: number, to: number) {
    this.off = from
    this.lim = to - from + 1
    return this
  }
  single() {
    this.mode = 'single'
    return this
  }
  maybeSingle() {
    this.mode = 'maybe'
    return this
  }

  then<A = Result, B = never>(
    ok?: ((v: Result) => A | PromiseLike<A>) | null,
    bad?: ((e: unknown) => B | PromiseLike<B>) | null,
  ): PromiseLike<A | B> {
    return Promise.resolve().then(() => this.run()).then(ok, bad)
  }

  private matched(): Row[] {
    return this.db.rows(this.table).filter((r) => this.filters.every((f) => f(r)))
  }

  private shape(rows: Row[], count?: number): Result {
    const copy = rows.map((r) => structuredClone(r))
    if (this.mode === 'single') {
      return copy.length === 1
        ? { data: copy[0], error: null }
        : { data: null, error: { code: 'PGRST116', message: `${copy.length} rows` } }
    }
    if (this.mode === 'maybe') {
      if (copy.length > 1) return { data: null, error: { code: 'PGRST116', message: 'many rows' } }
      return { data: copy[0] ?? null, error: null }
    }
    return { data: copy, error: null, ...(count !== undefined ? { count } : {}) }
  }

  private run(): Result {
    const db = this.db
    if (db.failOn?.(this.table, this.op)) {
      return { data: null, error: { message: `injected ${this.op} failure` } }
    }
    const table = db.rows(this.table)
    if (this.op === 'select') {
      let rows = this.matched()
      for (const o of [...this.orders].reverse()) {
        rows = [...rows].sort((a, b) => {
          const x = a[o.col], y = b[o.col]
          if (x == null || y == null) return x == y ? 0 : x == null ? 1 : -1
          const c = String(x) < String(y) ? -1 : String(x) > String(y) ? 1 : 0
          return o.asc ? c : -c
        })
      }
      const total = rows.length
      if (this.countHead) return { data: null, error: null, count: total }
      if (this.lim !== null) rows = rows.slice(this.off, this.off + this.lim)
      return this.shape(rows, this.counting ? total : undefined)
    }
    if (this.op === 'insert') {
      const now = new Date().toISOString()
      const fresh = this.payload.map((p) => ({
        id: crypto.randomUUID(),
        created_at: now,
        ...structuredClone(db.defaults[this.table] ?? {}),
        ...structuredClone(p),
      }))
      const all = [...table]
      for (const r of fresh) {
        all.push(r)
        const err = db.violation(this.table, r, null, all)
        if (err) return { data: null, error: err }
      }
      table.push(...fresh)
      db.writes.push({ table: this.table, op: 'insert', rows: structuredClone(fresh), as: this.as })
      return this.returning ? this.shape(fresh) : { data: null, error: null }
    }
    if (this.op === 'update') {
      const rows = this.matched()
      for (const r of rows) {
        const next = { ...r, ...structuredClone(this.values) }
        const err = db.violation(this.table, next, r, table.map((t) => (t === r ? next : t)))
        if (err) return { data: null, error: err }
      }
      for (const r of rows) Object.assign(r, structuredClone(this.values))
      if (rows.length > 0) {
        db.writes.push({
          table: this.table,
          op: 'update',
          rows: structuredClone(rows),
          values: structuredClone(this.values),
          as: this.as,
        })
      }
      return this.returning ? this.shape(rows) : { data: null, error: null }
    }
    const rows = this.matched()
    db.tables[this.table] = table.filter((r) => !rows.includes(r))
    if (rows.length > 0) {
      db.writes.push({ table: this.table, op: 'delete', rows: structuredClone(rows), as: this.as })
    }
    return this.returning ? this.shape(rows) : { data: null, error: null }
  }
}

/** A model provider that answers from a queue and records every call. */
export class FakeModel {
  calls: { url: string; body: Record<string, unknown> }[] = []
  replies: (string | { status: number })[] = []

  reply(...texts: (string | { status: number })[]) {
    this.replies.push(...texts)
    return this
  }
}

export const MODEL_BASE = 'https://models.example/v1'

export interface Harness {
  db: FakeDb
  model: FakeModel
  /** Every URL fetched, model calls included. */
  fetched: string[]
  deps: Deps
  clock: { now: Date }
}

/** Deps over one FakeDb and a fetch that answers model calls from `model`
    and refuses everything else (nothing else should ever be fetched). */
export function harness(env: Record<string, string> = {}): Harness {
  const db = new FakeDb()
  const model = new FakeModel()
  const fetched: string[] = []
  const clock = { now: new Date('2026-11-23T15:00:00Z') }
  const fetchImpl: FetchImpl = (input, init) => {
    const url = String(input)
    fetched.push(url)
    if (url === `${MODEL_BASE}/chat/completions`) {
      const body = JSON.parse(String(init?.body ?? '{}'))
      model.calls.push({ url, body })
      const next = model.replies.shift()
      if (next === undefined) {
        return Promise.resolve(new Response('no reply queued', { status: 500 }))
      }
      if (typeof next !== 'string') {
        return Promise.resolve(new Response('upstream', { status: next.status }))
      }
      return Promise.resolve(
        new Response(
          JSON.stringify({
            choices: [{ message: { content: next } }],
            usage: { prompt_tokens: 10, completion_tokens: 5, total_tokens: 15 },
          }),
          { headers: { 'content-type': 'application/json' } },
        ),
      )
    }
    return Promise.resolve(new Response('not reachable from a test', { status: 599 }))
  }
  return {
    db,
    model,
    fetched,
    clock,
    deps: {
      env: (k) => env[k],
      admin: db.asDb(),
      userDb: (token) => db.view(token),
      fetch: fetchImpl,
      now: () => new Date(clock.now),
    },
  }
}

export const ORG = '11111111-1111-4111-8111-111111111111'
export const OTHER_ORG = '22222222-2222-4222-8222-222222222222'

export interface Person {
  userId: string
  token: string
  memberId: string
  role: string
}

const uuidFor = (n: number, block: string) =>
  `${block}${String(n).padStart(4, '0')}-0000-4000-8000-${String(n).padStart(12, '0')}`

/** One person per role in ORG ("Maple Grove"), each with a token; a
    consultant granted relationships and governance; an expired member; a
    stranger who belongs nowhere. `ops_memberships` answers per caller as
    0005's does. An active helm_chat route on a keyless provider, and usage
    claims that always pass. */
export function opsHarness(env: Record<string, string> = {}) {
  const h = harness(env)
  const { db } = h
  db.seed('organizations', {
    id: ORG,
    name: 'Maple Grove',
    default_locale: 'en',
    closing_requested_at: null,
    purge_after: null,
  })
  const people: Record<string, Person> = {}
  const roles = [
    'owner',
    'admin',
    'manager',
    'professional',
    'member',
    'consultant',
    'viewer',
    'expired',
    'stranger',
  ]
  roles.forEach((role, i) => {
    const userId = uuidFor(i + 1, '3333')
    const token = `jwt-${role}`
    db.users[token] = { id: userId, email: `${role}@maple.example` }
    const memberId = uuidFor(i + 1, '4444')
    people[role] = { userId, token, memberId, role }
    if (role === 'stranger') return
    db.seed('organization_members', {
      id: memberId,
      organization_id: ORG,
      user_id: userId,
      role: role === 'expired' ? 'member' : role,
      granted_modules: role === 'consultant' ? ['relationships', 'governance'] : [],
      access_expires_at: role === 'expired' ? '2026-01-01T00:00:00Z' : null,
    })
  })
  db.rpcs['ops_memberships'] = (_a, as) => {
    const u = as ? db.users[as] : null
    if (!u) return []
    return db.rows('organization_members').filter((m) => m.user_id === u.id).map((m) => {
      const o = db.rows('organizations').find((x) => x.id === m.organization_id) ?? {}
      const expired = m.access_expires_at != null &&
        String(m.access_expires_at) <= h.clock.now.toISOString()
      return {
        organization_id: m.organization_id,
        member_id: m.id,
        name: o.name,
        role: m.role,
        granted_modules: m.granted_modules,
        access_expires_at: m.access_expires_at,
        expired,
        closing: o.closing_requested_at != null,
        purge_after: o.purge_after ?? null,
      }
    })
  }
  const [p] = db.seed('ai_model_providers', {
    provider_key: 'selfhost',
    base_url: MODEL_BASE,
    secret_ref: null,
    status: 'active',
    metadata: { input_cents_per_mtok: 10, output_cents_per_mtok: 20, cost_ccy: 'USD' },
  })
  db.seed('ai_model_routes', {
    route_key: 'helm_chat',
    operation: 'chat',
    provider_id: p.id,
    model_name: 'helm-model',
    priority: 1,
    status: 'active',
    config: {},
  })
  db.rpcs['ops_erase_account'] = (args) => {
    const uid = String(args.p_user)
    const memberships = db.rows('organization_members').filter((m) => m.user_id === uid)
    const blocked: string[] = []
    const emptied: string[] = []
    for (const membership of memberships) {
      const orgId = String(membership.organization_id)
      const org = db.rows('organizations').find((o) => o.id === orgId) ?? {}
      const others = db.rows('organization_members').filter((m) =>
        m.organization_id === orgId && m.user_id !== uid
      )
      if (others.length === 0) {
        if (org.closing_requested_at == null) emptied.push(orgId)
      } else if (
        membership.role === 'owner' && org.closing_requested_at == null &&
        !others.some((m) => m.role === 'owner')
      ) {
        blocked.push(orgId)
      }
    }
    if (blocked.length > 0) return { error: 'last_owner', org_ids: blocked }
    const memberIds = memberships.map((m) => String(m.id))
    const keys = db.rows('helm_chat_attachments')
      .filter((x) => memberIds.includes(String(x.member_id)))
      .map((x) => String(x.storage_path ?? ''))
      .filter((x) => x !== '')
      .sort()
    const operationId = typeof args.p_operation_id === 'string' ? args.p_operation_id : null
    if (operationId) {
      db.rows('ops_erasure_operations').push({
        operation_id: operationId,
        erased_user_id: uid,
        status: 'account_deleted',
        created_at: new Date().toISOString(),
      })
    }
    db.rows('ops_erasure_cleanups').push({
      erased_user_id: uid,
      bucket: 'helm-chat-attachments',
      storage_keys: keys,
      attempts: 0,
      created_at: new Date().toISOString(),
    })
    const user = Object.values(db.users).find((u) => u.id === uid)
    const email = String(user?.email ?? '').toLowerCase()
    db.tables['org_invites'] = db.rows('org_invites').filter((x) =>
      String(x.email ?? '').toLowerCase() !== email
    )
    for (const orgId of emptied) {
      const org = db.rows('organizations').find((o) => o.id === orgId)
      if (org) {
        org.closing_requested_at = h.clock.now.toISOString()
        org.closing_requested_by = null
        org.purge_after = new Date(h.clock.now.getTime() + 30 * 86_400_000).toISOString()
      }
    }
    for (const table of [
      'helm_chat_attachments',
      'helm_memories',
      'helm_messages',
      'helm_proposals',
      'helm_threads',
      'notifications',
    ]) {
      db.tables[table] = db.rows(table).filter((x) => !memberIds.includes(String(x.member_id)))
    }
    db.tables['organization_members'] = db.rows('organization_members').filter((x) =>
      x.user_id !== uid
    )
    db.tables['profiles'] = db.rows('profiles').filter((x) => x.id !== uid)
    for (const table of ['ai_usage_claims', 'ai_telemetry_events']) {
      for (const row of db.rows(table)) {
        if (row.user_id === uid) row.user_id = null
      }
    }
    db.deletedUsers.push(uid)
    return {
      ok: true,
      bucket: 'helm-chat-attachments',
      storage_keys: keys,
      closing_org_ids: emptied,
    }
  }
  db.rpcs['ops_team'] = () =>
    db.rows('organization_members').filter((m) => m.organization_id === ORG).map((m) => ({
      member_id: m.id,
      user_id: m.user_id,
      display_name: '',
      role: m.role,
    }))
  db.rpcs['ops_row_sync_write'] = async (args, as) => {
    const table = String(args.p_table ?? '')
    const rowId = String(args.p_row_id ?? '')
    const operationId = String(args.p_operation_id ?? '')
    const orgId = String(args.p_organization_id ?? '')
    const action = String(args.p_action ?? '')
    const body = (args.p_body ?? {}) as Row
    const userId = as == null ? null : db.users[as]?.id ?? null
    const fingerprint = JSON.stringify([table, rowId, orgId, args.p_base_revision ?? null, action, body])
    const receipts = db.rows('ops_row_sync_operations')
    const prior = receipts.find((r) => r.user_id === userId && r.operation_id === operationId)
    if (prior) {
      if (prior.request_fingerprint !== fingerprint) throw new Error('key_conflict')
      return structuredClone(prior.result)
    }
    let revision = Number((db.rows(table).find((r) => r.id === rowId)?.sync_revision ?? 0)) + 1
    if (action === 'insert') {
      if (db.rows(table).some((r) => r.id === rowId)) throw new Error('key_conflict')
      const inserted = await db.from(table, as).insert({
        id: rowId,
        organization_id: orgId,
        sync_revision: revision,
        ...structuredClone(body),
      }).select('id').single()
      if (inserted.error || !inserted.data) throw new Error(inserted.error?.message ?? 'write_failed')
    } else if (action === 'update') {
      const current = db.rows(table).find((r) => r.id === rowId && r.organization_id === orgId)
      if (!current) throw new Error('sync_conflict')
      const updated = await db.from(table, as).update(structuredClone(body)).eq('id', rowId).eq(
        'organization_id',
        orgId,
      ).select('id')
      if (updated.error) throw new Error(updated.error.message)
      if (((updated.data ?? []) as Row[]).length === 0) throw new Error('not_allowed')
      current.sync_revision = revision
      if (table === 'plans' && body.status === 'active') {
        for (const step of db.rows('plan_steps').filter((r) => r.plan_id === rowId)) {
          if (!db.rows('tasks').some((r) => r.source_type === 'plan_step' && r.source_id === step.id)) {
            db.seed('tasks', {
              organization_id: orgId,
              title: step.title,
              status: 'open',
              source_type: 'plan_step',
              source_id: step.id,
            })
          }
        }
      }
    } else {
      throw new Error('bad_sync_write')
    }
    const result = {
      result: 'ok',
      revision,
      table,
      row_id: rowId,
      organization_id: orgId,
      action,
    }
    receipts.push({
      user_id: userId,
      operation_id: operationId,
      table_name: table,
      row_id: rowId,
      organization_id: orgId,
      request_fingerprint: fingerprint,
      result,
      created_at: new Date().toISOString(),
    })
    return structuredClone(result)
  }
  let n = 0
  db.rpcs['ops_claim_ai_usage'] = () => ({ allowed: true, claim_id: `claim-${++n}` })
  const useWriteToken = (args: Row, kind: string, as: string | null): boolean => {
    const userId = as == null ? null : db.users[as]?.id
    const tokens = db.rows('helm_write_tokens')
    const token = tokens.find((t) =>
      t.id === args.p_token && t.organization_id === args.p_org && t.kind === kind &&
      t.user_id === userId
    )
    if (!token) return false
    db.tables.helm_write_tokens = tokens.filter((t) => t !== token)
    return true
  }
  db.rpcs['ops_helm_draft_comms'] = (args, as) => {
    if (!useWriteToken(args, 'comms', as)) return { error: 'not_allowed' }
    const [draft] = db.seed('comms_drafts', {
      organization_id: args.p_org,
      channel: args.p_channel,
      subject: args.p_subject,
      body_en: args.p_body_en,
      body_fr: args.p_body_fr,
      to_address: args.p_to_address,
      status: 'draft',
      origin: 'helm',
    })
    return { id: draft.id }
  }
  db.rpcs['ops_helm_draft_plan'] = (args, as) => {
    if (!useWriteToken(args, 'plan', as)) return { error: 'not_allowed' }
    const [plan] = db.seed('plans', {
      organization_id: args.p_org,
      title: args.p_title,
      status: 'proposed',
      origin: 'helm',
    })
    const steps = Array.isArray(args.p_steps) ? args.p_steps as Row[] : []
    steps.forEach((st, i) =>
      db.seed('plan_steps', {
        organization_id: args.p_org,
        plan_id: plan.id,
        position: i + 1,
        title: st.title,
        offset_days: st.offset_days,
      })
    )
    return { plan_id: plan.id }
  }
  db.rpcs['ops_helm_draft_document'] = (args, as) => {
    if (!useWriteToken(args, 'document', as)) return { error: 'not_allowed' }
    const text = String(args.p_text ?? '')
    const hash = text.length.toString(16).padStart(64, '0')
    const [doc] = db.seed('documents', {
      organization_id: args.p_org,
      title: args.p_title,
      folder_path: args.p_folder_path,
      kind: args.p_kind,
      status: 'draft',
    })
    const [version] = db.seed('document_versions', {
      organization_id: args.p_org,
      document_id: doc.id,
      version_no: 1,
      storage_path: `${args.p_org}/${doc.id}/v1`,
      content: text,
      content_hash: hash,
    })
    doc.current_version_id = version.id
    doc.content_hash = hash
    return { document_id: doc.id, version_id: version.id }
  }
  db.rpcs['ops_start_workflow'] = (args, as) => {
    const wf = db.rows('workflows').find((w) => w.id === args.p_workflow)
    if (!wf) return { error: 'not_found' }
    const steps = Array.isArray(wf.steps) ? wf.steps as Row[] : []
    if (steps.length === 0) return { error: 'no_steps' }
    const [run] = db.seed('workflow_runs', {
      id: args.p_run_id ?? crypto.randomUUID(),
      organization_id: wf.organization_id,
      workflow_id: wf.id,
      status: 'done',
      subject_type: args.p_subject_type ?? null,
      subject_id: args.p_subject_id ?? null,
    })
    db.writes.push({ table: 'workflow_runs', op: 'insert', rows: [structuredClone(run)], as })
    for (const st of steps) {
      db.seed('tasks', {
        organization_id: wf.organization_id,
        title: st.title,
        status: 'open',
        source_type: 'workflow_run',
        source_id: run.id,
      })
    }
    return { id: run.id }
  }
  db.rpcs['ops_fire_workflow'] = (args) => {
    const wf = db.rows('workflows').find((w) => w.id === args.p_workflow)
    if (!wf) return { error: 'not_found' }
    const steps = Array.isArray(wf.steps) ? wf.steps as Row[] : []
    const [run] = db.seed('workflow_runs', {
      organization_id: wf.organization_id,
      workflow_id: wf.id,
      fired_at: new Date().toISOString(),
      status: steps.length === 0 ? 'failed' : 'done',
      ops_sweep_run_id: args.p_sweep_run,
      error: steps.length === 0 ? 'no_steps' : null,
    })
    for (const st of steps) {
      db.seed('tasks', {
        organization_id: wf.organization_id,
        title: st.title,
        status: 'open',
        source_type: 'workflow_run',
        source_id: run.id,
      })
    }
    return steps.length === 0 ? { error: 'no_steps', id: run.id } : { id: run.id }
  }
  db.defaults['helm_proposals'] = { status: 'proposed', result: {}, decided_at: null }
  db.defaults['helm_memories'] = { confirmed_at: null }
  db.defaults['tasks'] = { status: 'open', priority: 'normal', links: [], recurrence: null }
  db.uniques['helm_proposals'] = [{
    cols: ['organization_id', 'payload_digest'],
    where: (r) => r.status === 'proposed' && r.payload_digest != null,
  }]
  db.uniques['tasks'] = [
    { cols: ['recurrence_of'], where: (r) => r.recurrence_of != null },
    { cols: ['organization_id', 'source_id'], where: (r) => r.source_type === 'filing' },
  ]
  db.uniques['crm_contacts'] = [{
    cols: ['organization_id', 'dedupe_key'],
    where: (r) => r.merged_into_id == null,
  }]
  // The terminal stages a test leans on (ops_terminal_guard).
  db.checks['tasks'] = (r, old) =>
    old && ['done', 'cancelled'].includes(String(old.status)) && r.status !== old.status
      ? { code: 'P0001', message: 'terminal_stage' }
      : null
  return { ...h, people }
}

export function post(
  body: Record<string, unknown>,
  token: string | null,
  headers: Record<string, string> = {},
): Request {
  return new Request('https://fn.example/ops-ai', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...headers,
    },
    body: JSON.stringify(body),
  })
}
