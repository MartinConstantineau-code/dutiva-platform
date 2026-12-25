/* Enrollment-key rotation verification endpoint. The administrator-issued
   invitation is rotation authority; the old key authorizes and the new key
   proves possession. This endpoint creates inert rotation evidence only. */

import { hexBytes } from './ed25519.ts'
import { fail, json } from './http.ts'
import { verifyEnrollmentRotationSignatures } from './managedEnrollmentRotation.ts'
import {
  combinedMinuteLimiter,
  type ManagedVerifierDeps,
  minuteLimiter,
  positiveInteger,
  type RateLimiter,
  readRequest,
  rpcMinuteLimiter,
  verifierRestConfig,
  verifierRpc,
  verifierTimestamp,
} from './managedVerifierTransport.ts'

export type ManagedEnrollmentRotationDeps = ManagedVerifierDeps

const MAX_BODY_BYTES = 32 * 1024
const MAX_RPC_RESPONSE_BYTES = 2 * 1024
const TRANSPORT_FIELDS = [
  'envelope',
  'token',
  'old_public_key_hex',
  'old_signature_hex',
  'new_public_key_hex',
  'new_signature_hex',
]

export async function handleManagedEnrollmentRotation(
  req: Request,
  deps: ManagedEnrollmentRotationDeps,
  allow: RateLimiter,
): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const nowSeconds = Math.floor((deps.now?.() ?? Date.now()) / 1000)
  if (!(await allow(nowSeconds))) return fail('rate_limited', 429)

  const raw = await readRequest(req, MAX_BODY_BYTES)
  if (!raw || raw.byteLength === 0) return fail('bad_json', 400)
  let body: Record<string, unknown>
  try {
    const parsed = JSON.parse(new TextDecoder().decode(raw))
    if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
      throw new Error('shape')
    }
    body = parsed as Record<string, unknown>
  } catch {
    return fail('bad_json', 400)
  }
  if (
    Object.keys(body).length !== TRANSPORT_FIELDS.length ||
    !TRANSPORT_FIELDS.every((field) => Object.hasOwn(body, field)) ||
    typeof body.token !== 'string' || !/^[0-9a-f]{64}$/.test(body.token) ||
    hexBytes(body.old_public_key_hex, 32 + 1952) === null ||
    hexBytes(body.old_signature_hex, 64 + 3309) === null ||
    hexBytes(body.new_public_key_hex, 32 + 1952) === null ||
    hexBytes(body.new_signature_hex, 64 + 3309) === null
  ) {
    return fail('bad_request', 400)
  }

  const verified = await verifyEnrollmentRotationSignatures(
    body.envelope,
    body.token,
    body.old_public_key_hex,
    body.old_signature_hex,
    body.new_public_key_hex,
    body.new_signature_hex,
  )
  if (!verified) return fail('refused', 422)

  const config = verifierRestConfig(deps, 'SENTINEL_ENROLLMENT_VERIFIER_JWT')
  if (!config) return fail('server_misconfigured', 500)
  const rotated = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_rotate_enrollment_key',
    {
      p_org: verified.envelope.tenant_id,
      p_asset: verified.envelope.asset_id,
      p_enrollment: verified.envelope.enrollment_id,
      p_invitation: verified.envelope.invitation_id,
      p_rotation: verified.envelope.rotation_id,
      p_old_key_fingerprint: verified.envelope.old_key_fingerprint,
      p_new_key_fingerprint: verified.envelope.new_key_fingerprint,
      p_old_public_key_hex: verified.oldPublicKeyHex,
      p_new_public_key_hex: verified.newPublicKeyHex,
      p_rotation_digest: verified.rotationDigest,
      p_token_digest: verified.envelope.token_digest,
      p_old_signature_hex: body.old_signature_hex,
      p_new_signature_hex: body.new_signature_hex,
      p_issued_at: verifierTimestamp(verified.envelope.issued_at),
      p_proof_expires_at: verifierTimestamp(verified.envelope.expires_at),
    },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!rotated.ok) return fail('verifier_unavailable', 503)
  if (rotated.data === null) return fail('refused', 422)
  if (typeof rotated.data !== 'object' || Array.isArray(rotated.data)) {
    return fail('verifier_unavailable', 503)
  }
  const outcome = rotated.data as Record<string, unknown>
  if (
    Object.keys(outcome).length !== 3 || outcome.rotation !== verified.envelope.rotation_id ||
    outcome.new_key_fingerprint !== verified.envelope.new_key_fingerprint ||
    typeof outcome.rotated_at !== 'string' || outcome.rotated_at.length > 64 ||
    Number.isNaN(Date.parse(outcome.rotated_at))
  ) {
    return fail('verifier_unavailable', 503)
  }
  return json({
    status: 'rotated',
    rotation_id: outcome.rotation,
    new_key_fingerprint: outcome.new_key_fingerprint,
    rotated_at: outcome.rotated_at,
  })
}

export function createManagedEnrollmentRotationHandler(
  deps: ManagedEnrollmentRotationDeps,
): (req: Request) => Promise<Response> {
  const limit = positiveInteger(deps.env('SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE'))
  if (!limit) return () => Promise.resolve(fail('server_misconfigured', 500))
  const config = verifierRestConfig(deps, 'SENTINEL_ENROLLMENT_VERIFIER_JWT')
  if (!config) return () => Promise.resolve(fail('server_misconfigured', 500))
  const allow = combinedMinuteLimiter(
    minuteLimiter(limit),
    rpcMinuteLimiter(
      deps,
      config.restUrl,
      config.jwt,
      'sentinel_enrollment_rate_limit',
      limit,
    ),
  )
  return (req) => handleManagedEnrollmentRotation(req, deps, allow)
}

export function liveManagedEnrollmentRotationDeps(): ManagedEnrollmentRotationDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
