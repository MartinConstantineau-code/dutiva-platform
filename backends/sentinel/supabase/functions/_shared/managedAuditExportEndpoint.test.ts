import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  createManagedAuditExportHandler,
  handleManagedAuditExport,
  type ManagedAuditExportDeps,
  minuteLimiter,
} from './managedAuditExportEndpoint.ts'

const org = '00000000-0000-0000-0000-000000000001'
const rowId = '00000000-0000-0000-0000-000000000002'
const command = '00000000-0000-0000-0000-000000000003'
const hashA = 'a'.repeat(64)
const hashB = 'b'.repeat(64)

const row = Object.freeze({
  sequence: 1,
  id: rowId,
  organization_id: org,
  command_id: command,
  action: 'recheck_execution',
  outcome: 'ready',
  actor_role: 'sentinel_dispatcher',
  detail: { purpose: 'fixture' },
  detail_text: '{"purpose": "fixture"}',
  created_at_epoch_microseconds: 1_700_000_000_000_000,
  previous_hash: null,
  row_hash: hashA,
})

const anchor = Object.freeze({
  anchor_version: 1,
  organization_id: org,
  sequence: 1,
  id: '00000000-0000-0000-0000-000000000005',
  row_hash: hashA,
  appended: true,
})

const page = Object.freeze({
  export_version: 1,
  hash_domain: 'DUTIVA-SENTINEL-MANAGED-AUDIT-V1',
  organization_id: org,
  after_sequence: 0,
  limit: 10,
  next_after_sequence: 1,
  has_more: false,
  rows: [row],
})

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown, secret = 'internal-secret', method = 'POST'): Request {
  return new Request('https://edge.example/', {
    method,
    headers: {
      'content-type': 'application/json',
      'x-sentinel-audit-export-secret': secret,
    },
    ...(method === 'POST' ? { body: typeof body === 'string' ? body : JSON.stringify(body) } : {}),
  })
}

function body(changes: Record<string, unknown> = {}) {
  return { organization_id: org, after_sequence: 0, limit: 10, anchor: false, ...changes }
}

function fixture(options: {
  anchored?: unknown
  anchorStatus?: number
  exported?: unknown
  exportStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_audit_export_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_audit_anchor_export')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.anchored === undefined ? anchor : options.anchored),
          { status: options.anchorStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_audit_service_export')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.exported === undefined ? page : options.exported),
          { status: options.exportStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedAuditExportDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_AUDIT_EXPORTER_JWT: 'audit-exporter-jwt',
        SENTINEL_AUDIT_EXPORT_SECRET: 'internal-secret',
        SENTINEL_AUDIT_EXPORT_SECRET_PREVIOUS: 'previous-secret',
      })[name],
    fetch: fetchImpl,
    now: () => 1_100_000,
  }
  return { calls, deps }
}

async function handle(
  input: unknown,
  options: Parameters<typeof fixture>[0] = {},
  secret?: string,
) {
  const f = fixture(options)
  const res = await handleManagedAuditExport(request(input, secret), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed audit export endpoint', () => {
  it('returns one exact bounded evidence page through the exporter principal', async () => {
    const { res, calls } = await handle(body())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual(page)
    expect(calls).toHaveLength(1)
    expect(calls[0].url.endsWith('/rpc/sentinel_managed_audit_service_export')).toBe(true)
    expect(calls[0].args).toEqual({ p_org: org, p_after_sequence: 0, p_limit: 10 })
  })

  it('refuses a wrong or missing internal caller secret before any database call', async () => {
    for (const secret of ['wrong', '']) {
      const { res, calls } = await handle(body(), {}, secret)
      expect(res.status).toBe(403)
      expect(calls).toEqual([])
    }
  })

  it('accepts the previous internal caller secret during a rotation overlap', async () => {
    const { res, calls } = await handle(body(), {}, 'previous-secret')
    expect(res.status).toBe(200)
    expect(calls.length).toBeGreaterThan(0)
  })

  it('refuses malformed input before any database call', async () => {
    const inputs = [
      '{',
      JSON.stringify({ ...body(), extra: true }),
      JSON.stringify(body({ organization_id: 'A0000000-0000-0000-0000-000000000001' })),
      JSON.stringify(body({ after_sequence: -1 })),
      JSON.stringify(body({ after_sequence: 0.5 })),
      JSON.stringify(body({ limit: 0 })),
      JSON.stringify(body({ limit: 101 })),
      JSON.stringify(body({ anchor: 'true' })),
      JSON.stringify({ organization_id: org, after_sequence: 0 }),
    ]
    for (const input of inputs) {
      const { res, calls } = await handle(input)
      expect(res.status).toBe(400)
      expect(calls).toEqual([])
    }
  })

  it('refuses non-POST methods before reading a body', async () => {
    const f = fixture()
    const res = await handleManagedAuditExport(
      request(body(), 'internal-secret', 'GET'),
      f.deps,
      minuteLimiter(10),
    )
    expect(res.status).toBe(405)
    expect(f.calls).toEqual([])
  })

  it('fails closed when the export RPC is unavailable or null', async () => {
    for (const options of [{ exportStatus: 500 }, { exported: null }]) {
      const { res, calls } = await handle(body(), options)
      expect(res.status).toBe(503)
      expect(calls).toHaveLength(1)
    }
  })

  it('fails closed on a mismatched or malformed export page', async () => {
    const malformed = [
      {},
      { ...page, extra: true },
      { ...page, export_version: 2 },
      { ...page, hash_domain: 'OTHER' },
      { ...page, organization_id: '00000000-0000-0000-0000-000000000009' },
      { ...page, after_sequence: 1 },
      { ...page, limit: 1 },
      { ...page, next_after_sequence: 0 },
      { ...page, rows: [{ ...row, row_hash: 'zz' }] },
      { ...page, rows: [{ ...row, detail: [] }] },
      { ...page, rows: [{ ...row, organization_id: '00000000-0000-0000-0000-000000000009' }] },
      { ...page, rows: [{ ...row, sequence: 0 }] },
      { ...page, has_more: true },
    ]
    for (const exported of malformed) {
      const { res } = await handle(body(), { exported })
      expect(res.status).toBe(503)
    }
  })

  it('fails closed on a broken page cursor or row ordering', async () => {
    const second = {
      ...row,
      sequence: 2,
      id: '00000000-0000-0000-0000-000000000004',
      previous_hash: hashA,
      row_hash: hashB,
    }
    for (
      const exported of [
        { ...page, rows: [row, second], next_after_sequence: 1 },
        { ...page, rows: [second, row], next_after_sequence: 1 },
        { ...page, rows: [], next_after_sequence: 1 },
      ]
    ) {
      const { res } = await handle(body(), { exported })
      expect(res.status).toBe(503)
    }
  })

  it('writes and validates a completeness anchor before the first page when requested', async () => {
    const { res, calls } = await handle(body({ anchor: true }))
    expect(res.status).toBe(200)
    expect(calls).toHaveLength(2)
    expect(calls[0].url.endsWith('/rpc/sentinel_managed_audit_anchor_export')).toBe(true)
    expect(calls[0].args).toEqual({ p_org: org })
    expect(calls[1].url.endsWith('/rpc/sentinel_managed_audit_service_export')).toBe(true)
  })

  it('fails closed when the completeness-anchor RPC is unavailable or malformed', async () => {
    const malformed = [
      { anchorStatus: 500 },
      { anchored: null },
      { anchored: { ...anchor, extra: true } },
      { anchored: { ...anchor, anchor_version: 2 } },
      { anchored: { ...anchor, organization_id: '00000000-0000-0000-0000-000000000009' } },
      { anchored: { ...anchor, sequence: 0 } },
      { anchored: { ...anchor, id: 'AAAAAAAA-0000-0000-0000-000000000005' } },
      { anchored: { ...anchor, row_hash: 'zz' } },
      { anchored: { ...anchor, appended: 'true' } },
    ]
    for (const options of malformed) {
      const { res, calls } = await handle(body({ anchor: true }), options)
      expect(res.status).toBe(503)
      expect(calls).toHaveLength(1)
      expect(calls[0].url.endsWith('/rpc/sentinel_managed_audit_anchor_export')).toBe(true)
    }
  })

  it('wires the isolated database-backed audit-export ceiling first', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedAuditExportDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_AUDIT_EXPORT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedAuditExportHandler(deps)(request(body()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_audit_export_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
    expect(f.calls[1].url.endsWith('/rpc/sentinel_managed_audit_service_export')).toBe(true)
  })

  it('fails closed when the database-backed audit-export ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedAuditExportDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_AUDIT_EXPORT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedAuditExportHandler(deps)(request(body()))
      expect(res.status).toBe(429)
      expect(f.calls).toHaveLength(1)
    }
  })

  it('fails closed when exporter configuration is absent', async () => {
    const f = fixture()
    const deps: ManagedAuditExportDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_AUDIT_EXPORT_SECRET' ? 'internal-secret' : undefined,
    }
    const res = await handleManagedAuditExport(request(body()), deps, minuteLimiter(10))
    expect(res.status).toBe(500)
    expect(f.calls).toEqual([])
  })

  it('does not let a previous secret become the primary configuration', async () => {
    const f = fixture()
    const deps: ManagedAuditExportDeps = {
      ...f.deps,
      env: (name) =>
        name === 'SENTINEL_AUDIT_EXPORT_SECRET_PREVIOUS' ? 'previous-secret' : undefined,
    }
    const res = await handleManagedAuditExport(
      request(body(), 'previous-secret'),
      deps,
      minuteLimiter(10),
    )
    expect(res.status).toBe(500)
    expect(f.calls).toEqual([])
  })
})
