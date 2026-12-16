import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  createManagedCommandHandler,
  handleManagedCommand,
  type ManagedCommandDeps,
  minuteLimiter,
} from './managedCommandEndpoint.ts'

const org = '00000000-0000-0000-0000-000000000001'
const plan = '00000000-0000-0000-0000-000000000007'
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
const publicKey = '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8'
const fingerprint = '56475aa75463474c0285df5dbf2bcab73da651358839e9b77481b2eab107708c'
const signature =
  'e9734129e30b8f88580013bf29f2bfa93518914ec5eeb4cab2f6c032a3434a462324c30e042d087ff454828d830ff23a310dd04a19ea9ea5fccafc57afc0670c'
const digest = '7ee39a2104ebd36efff8e7ddc83cf88a4fce9a6b570cdffc52cea7748c53fe43'

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown, secret = 'internal-secret'): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-sentinel-command-secret': secret,
    },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function commandBody(changes: Record<string, unknown> = {}) {
  return {
    plan_id: plan,
    envelope,
    parameters_hex: payloadHex,
    signature_hex: signature,
    ...changes,
  }
}

function fixture(options: {
  signerRows?: unknown
  admission?: unknown
  signerStatus?: number
  admissionStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_command_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_signer_key')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.signerRows ?? [{ public_key_hex: publicKey, key_fingerprint: fingerprint }],
          ),
          {
            status: options.signerStatus ?? 200,
          },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_admit_command')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.admission === undefined ? command : options.admission),
          {
            status: options.admissionStatus ?? 200,
          },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedCommandDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_COMMAND_VERIFIER_JWT: 'verifier-jwt',
        SENTINEL_COMMAND_SECRET: 'internal-secret',
        SENTINEL_COMMAND_SECRET_PREVIOUS: 'previous-secret',
      })[name],
    fetch: fetchImpl,
    now: () => 1_100_000,
  }
  return { calls, deps }
}

async function handle(body: unknown, options: Parameters<typeof fixture>[0] = {}, secret?: string) {
  const f = fixture(options)
  const res = await handleManagedCommand(request(body, secret), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed command admission endpoint', () => {
  it('verifies and admits through the narrow verifier role with exact server authority', async () => {
    const { res, calls } = await handle(commandBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'admitted', command_id: command })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_signer_key',
      'sentinel_managed_admit_command',
    ])
    expect(calls[0].args).toEqual({ p_org: org, p_key_id: 'fixture-key' })
    expect(calls[1].args).toEqual({
      p_org: org,
      p_plan: plan,
      p_command: command,
      p_asset: envelope.asset_id,
      p_enrollment: envelope.enrollment_id,
      p_actor: envelope.actor_id,
      p_grant: envelope.grant_id,
      p_approval: envelope.approval_id,
      p_capability: 'host_firewall',
      p_policy_version: 1,
      p_parameters_digest: envelope.parameters_sha256,
      p_signer_key_id: 'fixture-key',
      p_nonce: digest,
      p_command_digest: digest,
      p_signature_hex: signature,
      p_signer_key_fingerprint: fingerprint,
      p_issued_at: '1970-01-01T00:16:40.000Z',
      p_expires_at: '1970-01-01T00:21:40.000Z',
    })
  })

  it('refuses a wrong or missing internal caller secret before any database call', async () => {
    for (const secret of ['wrong', '']) {
      const { res, calls } = await handle(commandBody(), {}, secret)
      expect(res.status).toBe(403)
      expect(calls).toEqual([])
    }
  })

  it('accepts the previous internal caller secret during a rotation overlap', async () => {
    const { res, calls } = await handle(commandBody(), {}, 'previous-secret')
    expect(res.status).toBe(200)
    expect(calls.length).toBeGreaterThan(0)
  })

  it('fails closed for plaintext non-loopback verifier transport before any database call', async () => {
    const f = fixture()
    const deps: ManagedCommandDeps = {
      ...f.deps,
      env: (name) =>
        ({
          SUPABASE_URL: 'http://db.example.com',
          SENTINEL_COMMAND_VERIFIER_JWT: 'verifier-jwt',
          SENTINEL_COMMAND_SECRET: 'internal-secret',
        })[name],
    }
    const res = await handleManagedCommand(request(commandBody()), deps, minuteLimiter(10))
    expect(res.status).toBe(500)
    expect(await res.json()).toEqual({ error: 'server_misconfigured' })
    expect(f.calls).toEqual([])
  })

  it('refuses malformed schema, uppercase UUIDs, extras and oversized parameters', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...commandBody(), extra: true }),
      JSON.stringify(commandBody({ plan_id: 'A0000000-0000-0000-0000-000000000007' })),
      JSON.stringify(commandBody({
        envelope: { ...envelope, command_id: 'A0000000-0000-0000-0000-000000000101' },
      })),
      JSON.stringify(commandBody({ envelope: { ...envelope, extra: 'field' } })),
      JSON.stringify(commandBody({ signature_hex: 'zz' })),
      JSON.stringify(commandBody({ parameters_hex: 'aa'.repeat(32 * 1024 + 1) })),
      JSON.stringify(commandBody({ parameters_hex: 'abc' })),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect([400, 422], `status ${res.status} for ${body.slice(0, 80)}`).toContain(res.status)
      expect(calls).toEqual([])
    }
  })

  it('verifies the payload and signature before admission', async () => {
    const alteredPayload = commandBody({ parameters_hex: `00${payloadHex.slice(2)}` })
    const alteredSignature = commandBody({ signature_hex: `0${signature.slice(1)}` })
    for (const body of [alteredPayload, alteredSignature]) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(422)
      expect(calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('does not admit for an unknown signer or SQL refusal', async () => {
    for (const options of [{ signerRows: [] }, { admission: null }]) {
      const { res, calls } = await handle(commandBody(), options)
      expect(res.status).toBe(422)
      expect(calls.length).toBe(options.signerRows ? 1 : 2)
    }
  })

  it('fails closed on verifier/database unavailability or malformed success', async () => {
    for (
      const options of [
        { signerStatus: 500 },
        { signerRows: {} },
        { signerRows: [{ public_key_hex: publicKey, key_fingerprint: '0'.repeat(64) }] },
        { admissionStatus: 500 },
        { admission: true },
        { admission: '00000000-0000-0000-0000-000000000999' },
      ]
    ) {
      const { res } = await handle(commandBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed command ceiling before signer lookup', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedCommandDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_COMMAND_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedCommandHandler(deps)(request(commandBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_command_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed command ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedCommandDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_COMMAND_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedCommandHandler(deps)(request(commandBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local authenticated-request ceiling', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedCommand(request(commandBody()), f.deps, allow)
    const second = await handleManagedCommand(request(commandBody()), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
