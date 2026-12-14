/* An in-memory stand-in for the supabase-js client, covering exactly the
   query surface the Press functions use (from/select/insert/update/delete,
   eq/neq/is/in/ilike/not-in/lt/lte/gt/gte, order, limit, single,
   maybeSingle, rpc, auth.getUser, auth.admin.deleteUser, storage upload,
   download and remove).
   No RLS: the handlers' own org/user filters are what it sees, and the
   membership answer is whatever the test's `rpc('is_press_member')` says.
   Unique indexes and check constraints a test cares about are declared on
   the instance, and every write lands in `writes` so a test can assert what
   was (and was not) touched. Test code only. */

import type { Db, Deps } from '../deps.ts'
import type { FetchImpl } from '../publicUrl.ts'

export type Row = Record<string, unknown>
type Err = { code?: string; message: string } | null
type Result = { data: unknown; error: Err; count?: number | null }

export interface Unique {
  cols: string[]
  where?: (r: Row) => boolean
  lower?: boolean
}

export interface Write {
  table: string
  op: 'insert' | 'update' | 'delete'
  rows: Row[]
  values?: Row
}

const eqv = (a: unknown, b: unknown) => String(a ?? '\u0000null') === String(b ?? '\u0000null')

export class FakeDb {
  tables: Record<string, Row[]> = {}
  uniques: Record<string, Unique[]> = {}
  checks: Record<string, (r: Row) => string | null> = {}
  defaults: Record<string, Row> = {}
  rpcs: Record<string, (args: Record<string, unknown>) => unknown> = {}
  users: Record<string, { id: string; email: string }> = {}
  writes: Write[] = []
  rpcCalls: { fn: string; args: Record<string, unknown> }[] = []
  deletedUsers: string[] = []
  removedObjects: string[] = []
  storageRemoveCalls = 0
  failStorageRemoveOnCalls = new Set<number>()
  objects: Record<string, { bytes: Uint8Array; contentType: string }> = {}
  failOn: ((table: string, op: string) => boolean) | null = null

  rows(table: string): Row[] {
    return (this.tables[table] ??= [])
  }

  seed(table: string, ...rows: Row[]): Row[] {
    const out = rows.map((r) => ({
      id: crypto.randomUUID(),
      created_at: new Date().toISOString(),
      ...r,
    }))
    this.rows(table).push(...out)
    return out
  }

  from(table: string) {
    return new Query(this, table)
  }

  rpc(fn: string, args: Record<string, unknown>): Promise<Result> {
    this.rpcCalls.push({ fn, args })
    const h = this.rpcs[fn]
    if (!h) return Promise.resolve({ data: null, error: { message: `no rpc ${fn}` } })
    try {
      return Promise.resolve({ data: h(args), error: null })
    } catch (e) {
      return Promise.resolve({ data: null, error: { message: (e as Error).message } })
    }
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
      deleteUser: (id: string) => {
        this.deletedUsers.push(id)
        return Promise.resolve({ data: {}, error: null })
      },
    },
  }

  storage = {
    from: (bucket: string) => ({
      upload: (
        key: string,
        bytes: Uint8Array,
        opts?: { contentType?: string; upsert?: boolean },
      ) => {
        const name = `${bucket}/${key}`
        if (this.objects[name] && opts?.upsert !== true) {
          return Promise.resolve({ data: null, error: { message: 'already exists' } })
        }
        this.objects[name] = {
          bytes: new Uint8Array(bytes),
          contentType: opts?.contentType ?? 'application/octet-stream',
        }
        return Promise.resolve({ data: { path: key }, error: null })
      },
      download: (key: string) => {
        const object = this.objects[`${bucket}/${key}`]
        if (!object) return Promise.resolve({ data: null, error: { message: 'not found' } })
        const exact = new Uint8Array(new ArrayBuffer(object.bytes.byteLength))
        exact.set(object.bytes)
        return Promise.resolve({
          data: new Blob([exact], { type: object.contentType }),
          error: null,
        })
      },
      remove: (keys: string[]) => {
        this.storageRemoveCalls += 1
        if (this.failStorageRemoveOnCalls.has(this.storageRemoveCalls)) {
          return Promise.resolve({ data: null, error: { message: 'storage unavailable' } })
        }
        this.removedObjects.push(...keys.map((k) => `${bucket}/${k}`))
        for (const k of keys) delete this.objects[`${bucket}/${k}`]
        return Promise.resolve({ data: [], error: null })
      },
    }),
  }

  violation(table: string, candidate: Row, others: Row[]): Err {
    const check = this.checks[table]?.(candidate)
    if (check) return { code: '23514', message: check }
    for (const u of this.uniques[table] ?? []) {
      if (u.where && !u.where(candidate)) continue
      const key = (r: Row) =>
        u.cols.map((c) => (u.lower ? String(r[c] ?? '').trim().toLowerCase() : String(r[c] ?? '')))
          .join('\u0001')
      const k = key(candidate)
      if (others.some((o) => o !== candidate && (!u.where || u.where(o)) && key(o) === k)) {
        return { code: '23505', message: `duplicate key on ${table}(${u.cols.join(',')})` }
      }
    }
    return null
  }

  asDb(): Db {
    return this as unknown as Db
  }
}

class Query implements PromiseLike<Result> {
  private op: 'select' | 'insert' | 'update' | 'delete' = 'select'
  private filters: ((r: Row) => boolean)[] = []
  private payload: Row[] = []
  private values: Row = {}
  private returning = false
  private countHead = false
  private orders: { col: string; asc: boolean; nullsFirst: boolean }[] = []
  private lim: number | null = null
  private mode: 'many' | 'single' | 'maybe' = 'many'

  constructor(private db: FakeDb, private table: string) {}

  select(_cols?: string, opts?: { count?: string; head?: boolean }) {
    if (this.op !== 'select') this.returning = true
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
  ilike(c: string, pattern: string) {
    const want = pattern.replace(/\\([\\%_])/g, '$1').toLowerCase()
    this.filters.push((r) => String(r[c] ?? '').toLowerCase() === want)
    return this
  }
  not(c: string, op: string, list: string) {
    if (op !== 'in') throw new Error(`fake: not.${op}`)
    const vs = list.replace(/^\(|\)$/g, '').split(',')
    this.filters.push((r) => !vs.some((v) => eqv(r[c], v)))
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
  order(col: string, opts?: { ascending?: boolean; nullsFirst?: boolean }) {
    this.orders.push({ col, asc: opts?.ascending ?? true, nullsFirst: opts?.nullsFirst ?? false })
    return this
  }
  limit(n: number) {
    this.lim = n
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

  private shape(rows: Row[]): Result {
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
    return { data: copy, error: null }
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
          if (x == null || y == null) return x == y ? 0 : (x == null) === o.nullsFirst ? -1 : 1
          const c = String(x) < String(y) ? -1 : String(x) > String(y) ? 1 : 0
          return o.asc ? c : -c
        })
      }
      if (this.countHead) return { data: null, error: null, count: rows.length }
      if (this.lim !== null) rows = rows.slice(0, this.lim)
      return this.shape(rows)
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
        const err = db.violation(this.table, r, all)
        if (err) return { data: null, error: err }
      }
      table.push(...fresh)
      db.writes.push({ table: this.table, op: 'insert', rows: structuredClone(fresh) })
      return this.returning ? this.shape(fresh) : { data: null, error: null }
    }
    if (this.op === 'update') {
      const rows = this.matched()
      for (const r of rows) {
        const next = { ...r, ...structuredClone(this.values) }
        const err = db.violation(this.table, next, table.map((t) => (t === r ? next : t)))
        if (err) return { data: null, error: err }
      }
      for (const r of rows) Object.assign(r, structuredClone(this.values))
      if (rows.length > 0) {
        db.writes.push({
          table: this.table,
          op: 'update',
          rows: structuredClone(rows),
          values: structuredClone(this.values),
        })
      }
      return this.returning ? this.shape(rows) : { data: null, error: null }
    }
    const rows = this.matched()
    db.tables[this.table] = table.filter((r) => !rows.includes(r))
    if (rows.length > 0) {
      db.writes.push({ table: this.table, op: 'delete', rows: structuredClone(rows) })
    }
    return this.returning ? this.shape(rows) : { data: null, error: null }
  }
}

type FakeReply = string | { status: number } | { text: string; usage?: boolean }

/** A model provider that answers from a queue and records every call. */
export class FakeModel {
  calls: { url: string; body: Record<string, unknown> }[] = []
  replies: FakeReply[] = []

  reply(...texts: FakeReply[]) {
    this.replies.push(...texts)
    return this
  }
}

export interface Harness {
  db: FakeDb
  model: FakeModel
  web: Map<string, () => Response | Promise<Response>>
  deps: Deps
}

/** Deps over one FakeDb (both the admin and the member client) and a fetch
    that answers model calls from `model`, other URLs from `web`. */
export function harness(env: Record<string, string> = {}): Harness {
  const db = new FakeDb()
  const model = new FakeModel()
  const web = new Map<string, () => Response | Promise<Response>>()
  const fetchImpl: FetchImpl = (input, init) => {
    const url = String(input)
    if (url.endsWith('/chat/completions')) {
      const body = JSON.parse(String(init?.body ?? '{}'))
      model.calls.push({ url, body })
      const next = model.replies.shift()
      if (next === undefined) {
        return Promise.resolve(new Response('no reply queued', { status: 500 }))
      }
      if (typeof next !== 'string' && 'status' in next) {
        return Promise.resolve(new Response('upstream', { status: next.status }))
      }
      const text = typeof next === 'string' ? next : next.text
      const withUsage = typeof next === 'string' || next.usage !== false
      return Promise.resolve(
        new Response(
          JSON.stringify({
            choices: [{ message: { content: text } }],
            ...(withUsage
              ? { usage: { prompt_tokens: 10, completion_tokens: 5, total_tokens: 15 } }
              : {}),
          }),
          { headers: { 'content-type': 'application/json' } },
        ),
      )
    }
    const h = web.get(url)
    return Promise.resolve(h ? h() : new Response('not found', { status: 404 }))
  }
  return {
    db,
    model,
    web,
    deps: { env: (k) => env[k], admin: db.asDb(), userDb: () => db.asDb(), fetch: fetchImpl },
  }
}

export const ORG = '11111111-1111-4111-8111-111111111111'
export const OTHER_ORG = '22222222-2222-4222-8222-222222222222'
export const USER = '33333333-3333-4333-8333-333333333333'
export const TOKEN = 'jwt-ada'

/** A desk with one member (USER, token TOKEN) of ORG, an active press_ai
    route on a keyless provider, and usage claims that always pass. */
export function deskHarness(env: Record<string, string> = {}): Harness {
  const h = harness(env)
  const { db } = h
  db.users[TOKEN] = { id: USER, email: 'ada@example.ca' }
  db.seed('press_orgs', {
    id: ORG,
    name: 'Maple Grove',
    slug: 'maple-grove',
    website: 'https://maplegrove.example',
  })
  db.seed('press_access', { org_id: ORG, user_id: USER, role: 'owner' })
  db.rpcs['is_press_member'] = (a) => a.check_org === ORG
  const [p] = db.seed('ai_model_providers', {
    provider_key: 'selfhost',
    base_url: 'https://models.example/v1',
    secret_ref: null,
    status: 'active',
    metadata: { input_cents_per_mtok: 10, output_cents_per_mtok: 20, cost_ccy: 'USD' },
  })
  db.seed('ai_model_routes', {
    route_key: 'press_ai',
    operation: 'chat',
    provider_id: p.id,
    model_name: 'press-model',
    priority: 1,
    status: 'active',
    config: {},
  })
  let n = 0
  db.rpcs['press_claim_ai_usage'] = () => ({ allowed: true, claim_id: `claim-${++n}` })
  const locks = new Map<string, string>()
  db.rpcs['press_acquire_lock'] = (a) => {
    const job = String(a.p_job)
    if (locks.has(job)) return false
    locks.set(job, String(a.p_instance))
    return true
  }
  db.rpcs['press_release_lock'] = (a) => {
    const job = String(a.p_job)
    if (locks.get(job) === String(a.p_instance)) locks.delete(job)
    return null
  }
  db.rpcs['press_orgs_due_for_purge'] = () => []
  db.rpcs['press_delete_account_access'] = (a) => {
    const uid = String(a.p_user)
    const blocked = db.rows('press_access').filter((x) => x.user_id === uid && x.role === 'owner')
      .map((x) => String(x.org_id)).filter((org) => {
        const team = db.rows('press_access').filter((x) => x.org_id === org && x.user_id !== uid)
        return team.length > 0 && !team.some((x) => x.role === 'owner')
      })
    if (blocked.length > 0) return { error: 'last_owner', org_ids: blocked }
    db.tables['press_access'] = db.rows('press_access').filter((x) => x.user_id !== uid)
    for (const org of db.rows('press_orgs')) {
      if (!db.rows('press_access').some((x) => x.org_id === org.id)) {
        org.closing_requested_at = new Date().toISOString()
        org.purge_after = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString()
      }
    }
    return { ok: true }
  }
  db.rpcs['press_erase_account'] = (a) => {
    const uid = String(a.p_user)
    const access = db.rpcs['press_delete_account_access']({ p_user: uid }) as Row
    if (access.error) return access
    const email = String(a.p_email ?? '').toLowerCase()
    const keys = db.rows('press_chat_attachments')
      .filter((x) => x.user_id === uid)
      .map((x) => String(x.storage_key ?? ''))
      .filter((x) => x !== '')
      .sort()
    const operationId = typeof a.p_operation_id === 'string' ? a.p_operation_id : null
    if (operationId) {
      db.rows('press_erasure_operations').push({
        operation_id: operationId,
        erased_user_id: uid,
        status: 'account_deleted',
        created_at: new Date().toISOString(),
      })
    }
    db.rows('press_erasure_cleanups').push({
      erased_user_id: uid,
      bucket: 'press-chat-attachments',
      storage_keys: keys,
      attempts: 0,
      created_at: new Date().toISOString(),
    })
    db.tables['press_invitations'] = db.rows('press_invitations').filter((x) =>
      x.claimed_by !== uid && String(x.email ?? '').toLowerCase() !== email
    )
    for (const table of [
      'press_chat_attachments',
      'press_chat_messages',
      'press_chat_threads',
      'press_memories',
    ]) {
      db.tables[table] = db.rows(table).filter((x) => x.user_id !== uid)
    }
    for (const table of ['ai_usage_claims', 'ai_telemetry_events']) {
      for (const row of db.rows(table)) {
        if (row.user_id === uid) row.user_id = null
      }
    }
    db.tables['profiles'] = db.rows('profiles').filter((x) => x.id !== uid)
    db.deletedUsers.push(uid)
    return { ok: true, bucket: 'press-chat-attachments', storage_keys: keys }
  }
  db.uniques['press_mentions'] = [{
    cols: ['org_id', 'url'],
    where: (r) => r.url !== '' && r.url != null,
  }]
  db.uniques['press_geo_prompts'] = [{ cols: ['org_id', 'prompt'], lower: true }]
  db.uniques['press_keywords'] = [{ cols: ['org_id', 'keyword'], lower: true }]
  db.uniques['press_list_members'] = [{ cols: ['list_id', 'contact_id'] }]
  db.defaults['press_suggestions'] = { status: 'pending' }
  db.defaults['press_geo_prompts'] = {
    result: 'unchecked',
    note: '',
    note_source: 'manual',
    checked_via: 'manual',
    checked_at: null,
  }
  db.uniques['press_suggestions'] = [{
    cols: ['org_id', 'kind', 'dedupe_key'],
    where: (r) => r.status === 'pending',
  }]
  return h
}

export function post(
  body: Record<string, unknown>,
  token: string | null = TOKEN,
  headers: Record<string, string> = {},
): Request {
  return new Request('https://fn.example/press-ai', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...headers,
    },
    body: JSON.stringify(body),
  })
}
