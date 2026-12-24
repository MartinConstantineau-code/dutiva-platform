import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  createManagedDispatchHandler,
  handleManagedDispatch,
  type ManagedDispatchDeps,
  minuteLimiter,
} from './managedDispatchEndpoint.ts'

const org = '00000000-0000-0000-0000-000000000001'
const command = '00000000-0000-0000-0000-000000000101'
const payloadText = '{"fixture":"firewall-policy-A"}'
const payloadHex = Array.from(new TextEncoder().encode(payloadText))
  .map((byte) => byte.toString(16).padStart(2, '0')).join('')
const envelope = Object.freeze({
  key_id: 'fixture-key',
  command_id: command,
  tenant_id: org,
  asset_id: '00000000-0000-0000-0000-000000000002',
  enrollment_id: '00000000-0000-0000-0000-000000000003',
  actor_id: '00000000-0000-0000-0000-000000000004',
  grant_id: '00000000-0000-0000-0000-000000000005',
  approval_id: '00000000-0000-0000-0000-000000000006',
  capability: 'host_firewall',
  policy_version: '1',
  parameters_sha256: '50f3ca301706596f8f08af76f2b5b50ce8a44550fe60afdb1c07d1ca50010371',
  issued_at: '1000',
  expires_at: '1300',
})
const signerPublicKey = '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8'
const signerFingerprint = '56475aa75463474c0285df5dbf2bcab73da651358839e9b77481b2eab107708c'
const devicePublicKey = 'ff'.repeat(32)
const deviceFingerprint = 'af9613760f72635fbdb44a5a0a63c39f12af30f950a6ee5c971be188e89c4051'
const signature =
  'e9734129e30b8f88580013bf29f2bfa93518914ec5eeb4cab2f6c032a3434a462324c30e042d087ff454828d830ff23a310dd04a19ea9ea5fccafc57afc0670c'

const work = Object.freeze({
  envelope,
  signature_hex: signature,
  parameters_hex: payloadHex,
  device_public_key_hex: devicePublicKey,
  device_key_fingerprint: deviceFingerprint,
  signer_public_key_hex: signerPublicKey,
  signer_key_fingerprint: signerFingerprint,
})

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown, secret = 'internal-secret'): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-sentinel-dispatch-secret': secret,
    },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function body(changes: Record<string, unknown> = {}) {
  return { organization_id: org, command_id: command, ...changes }
}

function fixture(options: {
  claim?: unknown
  work?: unknown
  recheck?: unknown
  claimStatus?: number
  workStatus?: number
  recheckStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_dispatcher_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_begin_dispatch')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.claim === undefined ? 'claimed' : options.claim),
          { status: options.claimStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_dispatch_work')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.work === undefined ? work : options.work),
          { status: options.workStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_recheck_execution')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.recheck === undefined ? 'ready' : options.recheck),
          { status: options.recheckStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedDispatchDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_DISPATCHER_JWT: 'dispatcher-jwt',
        SENTINEL_DISPATCH_SECRET: 'internal-secret',
        SENTINEL_DISPATCH_SECRET_PREVIOUS: 'previous-secret',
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
  const res = await handleManagedDispatch(request(input, secret), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed dispatch preflight endpoint', () => {
  it('claims, verifies the exact package and rechecks before answering', async () => {
    const { res, calls } = await handle(body())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'verified_at_recheck', command_id: command, work })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_begin_dispatch',
      'sentinel_managed_dispatch_work',
      'sentinel_managed_recheck_execution',
    ])
    for (const call of calls) {
      expect(call.args).toEqual({ p_org: org, p_command: command })
    }
  })

  it('continues an exact retry after an existing claim', async () => {
    const { res } = await handle(body(), { claim: 'already_claimed' })
    expect(res.status).toBe(200)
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
      JSON.stringify(body({ command_id: 'not-a-uuid' })),
      JSON.stringify({ organization_id: org }),
    ]
    for (const input of inputs) {
      const { res, calls } = await handle(input)
      expect(res.status).toBe(400)
      expect(calls).toEqual([])
    }
  })

  it('stops without work lookup when the claim is refused or malformed', async () => {
    for (const [claim, status] of [['refused', 422], [null, 422], [true, 503]] as const) {
      const { res, calls } = await handle(body(), { claim })
      expect(res.status).toBe(status)
      expect(calls).toHaveLength(1)
    }
  })

  it('stops before recheck when work is absent or refused by current authority', async () => {
    const { res, calls } = await handle(body(), { work: null })
    expect(res.status).toBe(422)
    expect(calls).toHaveLength(2)
    expect(calls[1].url.endsWith('/rpc/sentinel_managed_dispatch_work')).toBe(true)
  })

  it('fails closed on malformed work shape or key material', async () => {
    const malformed = [
      {},
      { ...work, extra: true },
      { ...work, envelope: { ...envelope, extra: true } },
      { ...work, envelope: { ...envelope, command_id: '00000000-0000-0000-0000-000000000102' } },
      { ...work, signature_hex: `0${signature.slice(1)}` },
      { ...work, parameters_hex: `00${payloadHex.slice(2)}` },
      { ...work, signer_key_fingerprint: '0'.repeat(64) },
      { ...work, device_key_fingerprint: '0'.repeat(64) },
      { ...work, signer_public_key_hex: 'zz' },
      { ...work, envelope: { ...envelope, issued_at: '900', expires_at: '1100' } },
    ]
    for (const value of malformed) {
      const { res, calls } = await handle(body(), { work: value })
      expect(res.status).toBe(503)
      expect(calls).toHaveLength(2)
    }
  })

  it('does not report ready when the immediate recheck refuses or malforms', async () => {
    for (const [recheck, status] of [['refused', 422], [null, 422], ['unclaimed', 503]] as const) {
      const { res, calls } = await handle(body(), { recheck })
      expect(res.status).toBe(status)
      expect(calls).toHaveLength(3)
    }
  })

  it('fails closed on database unavailability', async () => {
    for (
      const options of [
        { claimStatus: 500 },
        { workStatus: 500 },
        { recheckStatus: 500 },
      ]
    ) {
      const { res } = await handle(body(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed dispatcher ceiling before the claim', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedDispatchDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_DISPATCH_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedDispatchHandler(deps)(request(body()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_dispatcher_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed dispatcher ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedDispatchDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_DISPATCH_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedDispatchHandler(deps)(request(body()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local request ceiling', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedDispatch(request(body()), f.deps, allow)
    const second = await handleManagedDispatch(request(body()), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
