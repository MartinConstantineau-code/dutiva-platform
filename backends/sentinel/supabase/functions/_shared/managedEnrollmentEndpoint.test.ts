import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import { handleManagedEnrollment, type ManagedEnrollmentDeps } from './managedEnrollmentEndpoint.ts'
import { minuteLimiter, rpcMinuteLimiter } from './managedVerifierTransport.ts'

const organization = '00000000-0000-0000-0000-000000000001'
const asset = '00000000-0000-0000-0000-000000000002'
const invitation = '00000000-0000-0000-0000-000000000003'
const enrollment = '00000000-0000-0000-0000-000000000004'
const enrolledThrough = '1970-01-16T11:00:00+00:00'
const token = 'a'.repeat(64)
const tokenDigest = 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb'
const publicKeyHex = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
const signatureHex =
  '053b9740b6129afa30a1d41191e21cbd5c6f477bdbf0cfc2be82c15b1eff3f56ef771dce5eb3ee295047cec4dc29f3af7a1539b97b963104ca1f6f576dfee908'

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function enrollmentBody(changes: Record<string, unknown> = {}) {
  return {
    organization,
    asset,
    invitation,
    token,
    publicKeyHex,
    signatureHex,
    ...changes,
  }
}

function fixture(options: {
  consumed?: unknown
  consumeStatus?: number
  expiry?: unknown
  expiryStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_managed_consume_invite')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.consumed === undefined ? enrollment : options.consumed),
          { status: options.consumeStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_enrollment_expiry')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.expiry === undefined ? enrolledThrough : options.expiry),
          { status: options.expiryStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedEnrollmentDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_ENROLLMENT_VERIFIER_JWT: 'enrollment-verifier-jwt',
      })[name],
    fetch: fetchImpl,
    now: () => 1_100_000,
  }
  return { calls, deps }
}

async function handle(body: unknown, options: Parameters<typeof fixture>[0] = {}) {
  const f = fixture(options)
  const res = await handleManagedEnrollment(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed enrollment verification endpoint', () => {
  it('verifies the V2 proof and consumes through the dedicated verifier role', async () => {
    const { res, calls } = await handle(enrollmentBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({
      status: 'enrolled',
      enrollment_id: enrollment,
      enrolled_through: enrolledThrough,
    })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_consume_invite',
      'sentinel_managed_enrollment_expiry',
    ])
    expect(calls[0].args).toEqual({
      p_org: organization,
      p_asset: asset,
      p_invitation: invitation,
      p_token_digest: tokenDigest,
      p_public_key_hex: publicKeyHex,
    })
    expect(calls[1].args).toEqual({
      p_org: organization,
      p_asset: asset,
      p_enrollment: enrollment,
    })
  })

  it('refuses malformed schema, uppercase UUIDs, extras and malformed hex before proof verification', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...enrollmentBody(), extra: true }),
      JSON.stringify(enrollmentBody({ organization: 'A0000000-0000-0000-0000-000000000001' })),
      JSON.stringify(enrollmentBody({ token: 'a'.repeat(63) })),
      JSON.stringify(enrollmentBody({ publicKeyHex: '00' })),
      JSON.stringify(enrollmentBody({ signatureHex: 'zz' })),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(400)
      expect(calls).toEqual([])
    }
  })

  it('verifies scope, token, key and signature before database access', async () => {
    const bodies = [
      enrollmentBody({ asset: '00000000-0000-0000-0000-000000000009' }),
      enrollmentBody({ token: 'b'.repeat(64) }),
      enrollmentBody({
        publicKeyHex: 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c',
      }),
      enrollmentBody({ signatureHex: `1${signatureHex.slice(1)}` }),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(422)
      expect(calls).toEqual([])
    }
  })

  it('does not enroll on SQL refusal and fails closed on database failure or malformed success', async () => {
    const refused = await handle(enrollmentBody(), { consumed: null })
    expect(refused.res.status).toBe(422)
    for (const options of [
      { consumeStatus: 500 },
      { consumed: true },
      { expiryStatus: 500 },
      { expiry: null },
      { expiry: true },
      { expiry: 'not-a-time' },
    ]) {
      const { res } = await handle(enrollmentBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('uses the database-backed enrollment ceiling and fails closed without it', async () => {
    const calls: Call[] = []
    const responses = [
      new Response('true', { status: 200 }),
      new Response('false', { status: 200 }),
      new Response('true', { status: 500 }),
      new Response('null', { status: 200 }),
    ]
    const deps: ManagedEnrollmentDeps = {
      env: () => undefined,
      fetch: (input, init) => {
        calls.push({ url: String(input), args: JSON.parse(String(init?.body ?? '{}')) })
        return Promise.resolve(responses.shift() ?? new Response('true', { status: 200 }))
      },
    }
    const allow = rpcMinuteLimiter(
      deps,
      'https://db.example/rest/v1',
      'enrollment-verifier-jwt',
      'sentinel_enrollment_rate_limit',
      2,
    )
    expect(await allow(0)).toBe(true)
    expect(await allow(60)).toBe(false)
    expect(await allow(120)).toBe(false)
    expect(await allow(180)).toBe(false)
    expect(calls).toHaveLength(4)
    expect(calls.every((call) => call.url.endsWith('/rpc/sentinel_enrollment_rate_limit'))).toBe(
      true,
    )
    expect(calls.every((call) => call.args.p_limit === 2)).toBe(true)
  })

  it('applies the instance-local enrollment-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedEnrollment(request(enrollmentBody()), f.deps, allow)
    const second = await handleManagedEnrollment(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
