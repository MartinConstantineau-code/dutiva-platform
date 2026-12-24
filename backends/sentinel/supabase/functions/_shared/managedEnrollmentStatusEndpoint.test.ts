import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalEnrollmentStatus,
  enrollmentStatusIsFresh,
  verifyEnrollmentStatusSignature,
} from './managedEnrollmentStatus.ts'
import {
  createManagedEnrollmentStatusHandler,
  handleManagedEnrollmentStatus,
  type ManagedEnrollmentStatusDeps,
} from './managedEnrollmentStatusEndpoint.ts'
import { minuteLimiter } from './managedVerifierTransport.ts'

const org = '00000000-0000-0000-0000-000000000001'
const asset = '00000000-0000-0000-0000-000000000002'
const enrollment = '00000000-0000-0000-0000-000000000003'
const status = '00000000-0000-0000-0000-000000000601'
const publicKeyHex = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
const keyFingerprint = 'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207'
const signatureHex =
  'e67b8604e58336b6ce158a26e08f02b4da2a54c0bd609327b2a7ac0edda2b3d6aec05a320bd3ac11fa99b0896d2c0757182eb2545c917b62754fc27d556fae03'
const statusDigest = '87bb789e02bf7c32579c78d781448b1e22bb9bdf01a035c4703f018db6394b83'
const enrolledThrough = '1970-01-16T11:00:00+00:00'
const envelope = Object.freeze({
  status_id: status,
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

function statusBody(changes: Record<string, unknown> = {}) {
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
    if (url.endsWith('/rpc/sentinel_managed_enrollment_status_poll')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.outcome === undefined
              ? {
                status_id: status,
                enrollment_state: 'active',
                organization_state: 'active',
                asset_state: 'active',
                enrolled_through: enrolledThrough,
              }
              : options.outcome,
          ),
          { status: options.outcomeStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedEnrollmentStatusDeps = {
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
  const res = await handleManagedEnrollmentStatus(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('canonical enrollment status proof', () => {
  it('verifies the fixed cross-runtime vector and exact digest', async () => {
    const verified = await verifyEnrollmentStatusSignature(envelope, publicKeyHex, signatureHex)
    expect(verified?.statusDigest).toBe(statusDigest)
    expect(verified?.publicKeyHex).toBe(publicKeyHex)
    expect(enrollmentStatusIsFresh(envelope, 1100)).toBe(true)
    expect(enrollmentStatusIsFresh(envelope, 999)).toBe(false)
    expect(enrollmentStatusIsFresh(envelope, 1300)).toBe(false)
    expect(new TextDecoder().decode(canonicalEnrollmentStatus(envelope)!)).toBe(
      'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V1\n' +
        `${status}\n${org}\n${asset}\n${enrollment}\n${keyFingerprint}\n1000\n1300\n`,
    )
  })

  it('refuses tampering, wrong keys and malformed shape', async () => {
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
      expect(await verifyEnrollmentStatusSignature(value, key, signature)).toBeNull()
    }
  })
})

describe('managed enrollment status endpoint', () => {
  it('verifies and polls through the enrollment verifier with exact proof facts', async () => {
    const { res, calls } = await handle(statusBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({
      status: 'enrollment_status',
      status_id: status,
      enrollment_state: 'active',
      organization_state: 'active',
      asset_state: 'active',
      enrolled_through: enrolledThrough,
    })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_enrollment_status_poll',
    ])
    expect(calls[0].args).toEqual({
      p_org: org,
      p_asset: asset,
      p_enrollment: enrollment,
      p_status: status,
      p_key_fingerprint: keyFingerprint,
      p_status_digest: statusDigest,
      p_issued_at: '1970-01-01T00:16:40.000Z',
      p_proof_expires_at: '1970-01-01T00:21:40.000Z',
    })
  })

  it('refuses malformed transport shape and bad proof before database access', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...statusBody(), extra: true }),
      JSON.stringify(statusBody({ public_key_hex: '00' })),
      JSON.stringify(statusBody({ signature_hex: 'zz' })),
      JSON.stringify(statusBody({ envelope: { ...envelope, extra: true } })),
      JSON.stringify(
        statusBody({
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

  it('refuses stale proof before database access because no mutation needs reconciliation', async () => {
    const f = fixture()
    f.deps.now = () => 1_400_000
    const res = await handleManagedEnrollmentStatus(
      request(statusBody()),
      f.deps,
      minuteLimiter(10),
    )
    expect(res.status).toBe(422)
    expect(f.calls).toEqual([])
  })

  it('does not return status on SQL refusal and fails closed on database failure or malformed success', async () => {
    const refused = await handle(statusBody(), { outcome: null })
    expect(refused.res.status).toBe(422)
    for (
      const options of [
        { outcomeStatus: 500 },
        { outcome: true },
        { outcome: { status_id: status } },
        { outcome: { status_id: status, enrollment_state: 'active' } },
        {
          outcome: {
            status_id: status,
            enrollment_state: 'active',
            organization_state: 'active',
            asset_state: 'active',
            enrolled_through: 42,
          },
        },
        {
          outcome: {
            status_id: enrollment,
            enrollment_state: 'active',
            organization_state: 'active',
            asset_state: 'active',
            enrolled_through: enrolledThrough,
          },
        },
        {
          outcome: {
            status_id: status,
            enrollment_state: 'missing',
            organization_state: 'active',
            asset_state: 'active',
            enrolled_through: enrolledThrough,
          },
        },
      ]
    ) {
      const { res } = await handle(statusBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed enrollment ceiling before status verification', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedEnrollmentStatusDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedEnrollmentStatusHandler(deps)(request(statusBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_enrollment_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed enrollment ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedEnrollmentStatusDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedEnrollmentStatusHandler(deps)(request(statusBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local status-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedEnrollmentStatus(request(statusBody()), f.deps, allow)
    const second = await handleManagedEnrollmentStatus(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
