import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalEnrollmentRenewal,
  enrollmentRenewalIsFresh,
  verifyEnrollmentRenewalSignature,
} from './managedEnrollmentRenewal.ts'
import {
  createManagedEnrollmentRenewalHandler,
  handleManagedEnrollmentRenewal,
  type ManagedEnrollmentRenewalDeps,
} from './managedEnrollmentRenewalEndpoint.ts'
import { minuteLimiter } from './managedVerifierTransport.ts'

const org = '00000000-0000-0000-0000-000000000001'
const asset = '00000000-0000-0000-0000-000000000002'
const enrollment = '00000000-0000-0000-0000-000000000003'
const renewal = '00000000-0000-0000-0000-000000000301'
const publicKeyHex = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
const keyFingerprint = 'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207'
const signatureHex =
  '4102d54e323b840a88f6a8796f3ebfd2719db7ec3318f610c74215aa0c7f1e8dcda6eb3d3063be9541eca47b234a09f835cb48d3059a3b9a004c203620e0210c'
const renewalDigest = '8676b77030cebfc779732052dfd7d36aae0fad30304e78a1cc41531223ae356e'
const renewedThrough = '1970-01-16T11:00:00+00:00'
const envelope = Object.freeze({
  renewal_id: renewal,
  tenant_id: org,
  asset_id: asset,
  enrollment_id: enrollment,
  key_fingerprint: keyFingerprint,
  issued_at: '1000',
  expires_at: '1300',
})

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function renewalBody(changes: Record<string, unknown> = {}) {
  return { envelope, public_key_hex: publicKeyHex, signature_hex: signatureHex, ...changes }
}

function fixture(options: {
  outcome?: unknown
  outcomeStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_enrollment_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_renew_enrollment')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.outcome === undefined
              ? { renewal, renewed_through: renewedThrough }
              : options.outcome,
          ),
          { status: options.outcomeStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedEnrollmentRenewalDeps = {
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
  const res = await handleManagedEnrollmentRenewal(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('canonical enrollment renewal proof', () => {
  it('verifies the fixed cross-runtime vector and exact digest', async () => {
    const verified = await verifyEnrollmentRenewalSignature(envelope, publicKeyHex, signatureHex)
    expect(verified?.renewalDigest).toBe(renewalDigest)
    expect(verified?.publicKeyHex).toBe(publicKeyHex)
    expect(enrollmentRenewalIsFresh(envelope, 1100)).toBe(true)
    expect(enrollmentRenewalIsFresh(envelope, 999)).toBe(false)
    expect(enrollmentRenewalIsFresh(envelope, 1300)).toBe(false)
    expect(new TextDecoder().decode(canonicalEnrollmentRenewal(envelope)!)).toBe(
      'DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V1\n' +
        `${renewal}\n${org}\n${asset}\n${enrollment}\n${keyFingerprint}\n1000\n1300\n`,
    )
  })

  it('refuses tampering, wrong keys, malformed shape; freshness stays SQL-reconcilable', async () => {
    const wrongKey = 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c'
    const cases: Array<[unknown, string, string]> = [
      [
        { ...envelope, tenant_id: '00000000-0000-0000-0000-000000000009' },
        publicKeyHex,
        signatureHex,
      ],
      [{ ...envelope, key_fingerprint: '0'.repeat(64) }, publicKeyHex, signatureHex],
      [{ ...envelope, extra: true }, publicKeyHex, signatureHex],
      [
        { ...envelope, tenant_id: 'A0000000-0000-0000-0000-000000000001' },
        publicKeyHex,
        signatureHex,
      ],
      [{ ...envelope, issued_at: '1000', expires_at: '1301' }, publicKeyHex, signatureHex],
      [envelope, wrongKey, signatureHex],
      [envelope, publicKeyHex, `1${signatureHex.slice(1)}`],
    ]
    for (const [value, key, signature] of cases) {
      expect(await verifyEnrollmentRenewalSignature(value, key, signature)).toBeNull()
    }
  })
})

describe('managed enrollment renewal endpoint', () => {
  it('verifies and renews through the enrollment verifier with exact proof facts', async () => {
    const { res, calls } = await handle(renewalBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({
      status: 'renewed',
      renewal_id: renewal,
      renewed_through: renewedThrough,
    })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_renew_enrollment',
    ])
    expect(calls[0].args).toEqual({
      p_org: org,
      p_asset: asset,
      p_enrollment: enrollment,
      p_renewal: renewal,
      p_key_fingerprint: keyFingerprint,
      p_renewal_digest: renewalDigest,
      p_signature_hex: signatureHex,
      p_issued_at: '1970-01-01T00:16:40.000Z',
      p_proof_expires_at: '1970-01-01T00:21:40.000Z',
    })
  })

  it('refuses malformed transport shape and bad proof before database access', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...renewalBody(), extra: true }),
      JSON.stringify(renewalBody({ public_key_hex: '00' })),
      JSON.stringify(renewalBody({ signature_hex: 'zz' })),
      JSON.stringify(renewalBody({ envelope: { ...envelope, extra: true } })),
      JSON.stringify(
        renewalBody({
          envelope: { ...envelope, tenant_id: 'A0000000-0000-0000-0000-000000000001' },
        }),
      ),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect([400, 422], `status ${res.status} for ${body.slice(0, 80)}`).toContain(res.status)
      expect(calls).toEqual([])
    }
  })

  it('lets SQL reconcile an exact proof after its signed freshness window', async () => {
    const f = fixture()
    f.deps.now = () => 1_400_000
    const res = await handleManagedEnrollmentRenewal(
      request(renewalBody()),
      f.deps,
      minuteLimiter(10),
    )
    expect(res.status).toBe(200)
    expect(f.calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_renew_enrollment',
    ])
  })

  it('does not renew on SQL refusal and fails closed on database failure or malformed success', async () => {
    const refused = await handle(renewalBody(), { outcome: null })
    expect(refused.res.status).toBe(422)
    for (
      const options of [
        { outcomeStatus: 500 },
        { outcome: true },
        { outcome: { renewal } },
        { outcome: { renewal, renewed_through: 42 } },
        { outcome: { renewal: enrollment, renewed_through: renewedThrough } },
      ]
    ) {
      const { res } = await handle(renewalBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed enrollment ceiling before renewal verification', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedEnrollmentRenewalDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedEnrollmentRenewalHandler(deps)(request(renewalBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_enrollment_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed enrollment ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedEnrollmentRenewalDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedEnrollmentRenewalHandler(deps)(request(renewalBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local renewal-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedEnrollmentRenewal(request(renewalBody()), f.deps, allow)
    const second = await handleManagedEnrollmentRenewal(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
