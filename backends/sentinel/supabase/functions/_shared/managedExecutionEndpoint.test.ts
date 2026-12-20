import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  createManagedExecutionHandler,
  handleManagedExecutionRecheck,
  type ManagedExecutionDeps,
  minuteLimiter,
} from './managedExecutionEndpoint.ts'

const org = '00000000-0000-0000-0000-000000000001'
const command = '00000000-0000-0000-0000-000000000101'

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown, secret = 'execution-secret'): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-sentinel-execution-secret': secret,
    },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function body(changes: Record<string, unknown> = {}) {
  return { organization_id: org, command_id: command, ...changes }
}

function fixture(options: {
  recheck?: unknown
  recheckStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_execution_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_execution_recheck')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.recheck === undefined ? 'ready' : options.recheck),
          { status: options.recheckStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedExecutionDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_EXECUTION_VERIFIER_JWT: 'execution-jwt',
        SENTINEL_EXECUTION_SECRET: 'execution-secret',
        SENTINEL_EXECUTION_SECRET_PREVIOUS: 'previous-secret',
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
  const res = await handleManagedExecutionRecheck(request(input, secret), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed execution precheck endpoint', () => {
  it('rechecks the exact command and returns only ready-at-recheck evidence', async () => {
    const { res, calls } = await handle(body())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'ready_at_recheck', command_id: command })
    expect(calls).toHaveLength(1)
    expect(calls[0].url.endsWith('/rpc/sentinel_managed_execution_recheck')).toBe(true)
    expect(calls[0].args).toEqual({ p_org: org, p_command: command })
  })

  it('refuses a wrong or missing execution caller secret before any database call', async () => {
    for (const secret of ['wrong', '']) {
      const { res, calls } = await handle(body(), {}, secret)
      expect(res.status).toBe(403)
      expect(calls).toEqual([])
    }
  })

  it('accepts the previous execution caller secret during a rotation overlap', async () => {
    const { res, calls } = await handle(body(), {}, 'previous-secret')
    expect(res.status).toBe(200)
    expect(calls).toHaveLength(1)
  })

  it('refuses malformed input before any database call', async () => {
    const inputs = [
      '{',
      JSON.stringify({ ...body(), extra: true }),
      JSON.stringify(body({ organization_id: 'A0000000-0000-0000-0000-000000000001' })),
      JSON.stringify(body({ command_id: 'not-a-uuid' })),
      JSON.stringify({ organization_id: org }),
    ]
    for (const input of inputs) {
      const { res, calls } = await handle(input)
      expect(res.status).toBe(400)
      expect(calls).toEqual([])
    }
  })

  it('does not report ready when the execution recheck refuses or malforms', async () => {
    for (const [recheck, status] of [['refused', 422], [null, 422], ['unclaimed', 503]] as const) {
      const { res, calls } = await handle(body(), { recheck })
      expect(res.status).toBe(status)
      expect(calls).toHaveLength(1)
    }
  })

  it('fails closed on database unavailability', async () => {
    const { res, calls } = await handle(body(), { recheckStatus: 500 })
    expect(res.status).toBe(503)
    expect(calls).toHaveLength(1)
  })

  it('wires the database-backed execution ceiling before the recheck', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedExecutionDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_EXECUTION_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedExecutionHandler(deps)(request(body()))
    expect(res.status).toBe(200)
    expect(f.calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_execution_rate_limit',
      'sentinel_managed_execution_recheck',
    ])
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed execution ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedExecutionDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_EXECUTION_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedExecutionHandler(deps)(request(body()))
      expect(res.status).toBe(429)
      expect(f.calls).toHaveLength(1)
    }
  })

  it('applies the instance-local request ceiling', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedExecutionRecheck(request(body()), f.deps, allow)
    const second = await handleManagedExecutionRecheck(request(body()), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
