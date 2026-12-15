import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalEnrollmentRotation,
  enrollmentRotationIsFresh,
  verifyEnrollmentRotationSignatures,
} from './managedEnrollmentRotation.ts'
import {
  createManagedEnrollmentRotationHandler,
  handleManagedEnrollmentRotation,
  type ManagedEnrollmentRotationDeps,
} from './managedEnrollmentRotationEndpoint.ts'
import { minuteLimiter } from './managedVerifierTransport.ts'

const org = '00000000-0000-0000-0000-000000000001'
const asset = '00000000-0000-0000-0000-000000000002'
const enrollment = '00000000-0000-0000-0000-000000000003'
const invitation = '00000000-0000-0000-0000-000000000004'
const rotation = '00000000-0000-0000-0000-000000000501'
const token = 'a'.repeat(64)
const tokenDigest = 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb'
const oldPublicKeyHex = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
const oldKeyFingerprint = 'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207'
const newPublicKeyHex = '91a28a0b74381593a4d9469579208926afc8ad82c8839b7644359b9eba9a4b3a'
const newKeyFingerprint = 'defe6330f78fcc11efd0fb28614f0d29d7b60d6e66c25c1c5b0f98fe505fc8bb'
const oldSignatureHex =
  '16e2722b8e54338c9fb94ff4d851ea393f903094a2393dd7380573afa73fc3bba31395901c1635b0085623cf357e06ac8a5ace6cc67e89584f2d86ebb7b1c907'
const newSignatureHex =
  '847e81c6d819f9b92398009b5d320fe962a31380137b9e593b7c3356c575ec18877bd01e0c2438506a84d38252f2c98de552e0cb90ae7d3102bede03c943f30d'
const rotationDigest = '003bbc9f9b720b16f569e9958cbdb478d68dbdf37f8ac273e83bb58eebc52b23'
const rotatedAt = '1970-01-16T11:00:00+00:00'
const envelope = Object.freeze({
  rotation_id: rotation,
  tenant_id: org,
  asset_id: asset,
  enrollment_id: enrollment,
  invitation_id: invitation,
  old_key_fingerprint: oldKeyFingerprint,
  new_key_fingerprint: newKeyFingerprint,
  token_digest: tokenDigest,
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

function rotationBody(changes: Record<string, unknown> = {}) {
  return {
    envelope,
    token,
    old_public_key_hex: oldPublicKeyHex,
    old_signature_hex: oldSignatureHex,
    new_public_key_hex: newPublicKeyHex,
    new_signature_hex: newSignatureHex,
    ...changes,
  }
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
    if (url.endsWith('/rpc/sentinel_managed_rotate_enrollment_key')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.outcome === undefined
              ? { rotation, new_key_fingerprint: newKeyFingerprint, rotated_at: rotatedAt }
              : options.outcome,
          ),
          { status: options.outcomeStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedEnrollmentRotationDeps = {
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
  const res = await handleManagedEnrollmentRotation(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('canonical enrollment rotation proof', () => {
  it('verifies the fixed cross-runtime vector and exact digest', async () => {
    const verified = await verifyEnrollmentRotationSignatures(
      envelope,
      token,
      oldPublicKeyHex,
      oldSignatureHex,
      newPublicKeyHex,
      newSignatureHex,
    )
    expect(verified?.rotationDigest).toBe(rotationDigest)
    expect(verified?.oldPublicKeyHex).toBe(oldPublicKeyHex)
    expect(verified?.newPublicKeyHex).toBe(newPublicKeyHex)
    expect(enrollmentRotationIsFresh(envelope, 1100)).toBe(true)
    expect(enrollmentRotationIsFresh(envelope, 999)).toBe(false)
    expect(enrollmentRotationIsFresh(envelope, 1300)).toBe(false)
    expect(new TextDecoder().decode(canonicalEnrollmentRotation(envelope)!)).toBe(
      'DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V1\n' +
        `${rotation}\n${org}\n${asset}\n${enrollment}\n${invitation}\n` +
        `${oldKeyFingerprint}\n${newKeyFingerprint}\n${tokenDigest}\n1000\n1300\n`,
    )
  })

  it('refuses tampering, wrong keys, token substitution and malformed shape', async () => {
    const wrongKey = 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c'
    const cases: Array<[unknown, string, string, string, string, string]> = [
      [
        { ...envelope, tenant_id: '00000000-0000-0000-0000-000000000009' },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, token_digest: '0'.repeat(64) },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, extra: true },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, tenant_id: 'A0000000-0000-0000-0000-000000000001' },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, issued_at: '1000', expires_at: '1301' },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, new_key_fingerprint: oldKeyFingerprint },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        envelope,
        'b'.repeat(64),
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [envelope, token, wrongKey, oldSignatureHex, newPublicKeyHex, newSignatureHex],
      [
        envelope,
        token,
        oldPublicKeyHex,
        `0${oldSignatureHex.slice(1)}`,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [envelope, token, oldPublicKeyHex, oldSignatureHex, wrongKey, newSignatureHex],
      [
        envelope,
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        `1${newSignatureHex.slice(1)}`,
      ],
    ]
    for (const [value, secret, oldKey, oldSignature, newKey, newSignature] of cases) {
      expect(
        await verifyEnrollmentRotationSignatures(
          value,
          secret,
          oldKey,
          oldSignature,
          newKey,
          newSignature,
        ),
      ).toBeNull()
    }
  })
})

describe('managed enrollment rotation endpoint', () => {
  it('verifies and rotates through the enrollment verifier with exact proof facts', async () => {
    const { res, calls } = await handle(rotationBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({
      status: 'rotated',
      rotation_id: rotation,
      new_key_fingerprint: newKeyFingerprint,
      rotated_at: rotatedAt,
    })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_rotate_enrollment_key',
    ])
    expect(calls[0].args).toEqual({
      p_org: org,
      p_asset: asset,
      p_enrollment: enrollment,
      p_invitation: invitation,
      p_rotation: rotation,
      p_old_key_fingerprint: oldKeyFingerprint,
      p_new_key_fingerprint: newKeyFingerprint,
      p_old_public_key_hex: oldPublicKeyHex,
      p_new_public_key_hex: newPublicKeyHex,
      p_rotation_digest: rotationDigest,
      p_token_digest: tokenDigest,
      p_old_signature_hex: oldSignatureHex,
      p_new_signature_hex: newSignatureHex,
      p_issued_at: '1970-01-01T00:16:40.000Z',
      p_proof_expires_at: '1970-01-01T00:21:40.000Z',
    })
  })

  it('refuses malformed transport shape and bad proof before database access', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...rotationBody(), extra: true }),
      JSON.stringify(rotationBody({ token: '00' })),
      JSON.stringify(rotationBody({ old_public_key_hex: '00' })),
      JSON.stringify(rotationBody({ new_signature_hex: 'zz' })),
      JSON.stringify(rotationBody({ envelope: { ...envelope, extra: true } })),
      JSON.stringify(
        rotationBody({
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
    const res = await handleManagedEnrollmentRotation(
      request(rotationBody()),
      f.deps,
      minuteLimiter(10),
    )
    expect(res.status).toBe(200)
    expect(f.calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_rotate_enrollment_key',
    ])
  })

  it('does not rotate on SQL refusal and fails closed on database failure or malformed success', async () => {
    const refused = await handle(rotationBody(), { outcome: null })
    expect(refused.res.status).toBe(422)
    for (
      const options of [
        { outcomeStatus: 500 },
        { outcome: true },
        { outcome: { rotation } },
        { outcome: { rotation, new_key_fingerprint: newKeyFingerprint, rotated_at: 42 } },
        {
          outcome: {
            rotation: enrollment,
            new_key_fingerprint: newKeyFingerprint,
            rotated_at: rotatedAt,
          },
        },
        { outcome: { rotation, new_key_fingerprint: oldKeyFingerprint, rotated_at: rotatedAt } },
      ]
    ) {
      const { res } = await handle(rotationBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed enrollment ceiling before rotation verification', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedEnrollmentRotationDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedEnrollmentRotationHandler(deps)(request(rotationBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_enrollment_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed enrollment ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedEnrollmentRotationDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedEnrollmentRotationHandler(deps)(request(rotationBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local rotation-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedEnrollmentRotation(request(rotationBody()), f.deps, allow)
    const second = await handleManagedEnrollmentRotation(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
