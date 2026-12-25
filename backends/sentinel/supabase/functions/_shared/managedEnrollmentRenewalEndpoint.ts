/* Enrollment-renewal verification endpoint. The device signs only identity
   maintenance for its already enrolled key; this endpoint creates inert
   renewal evidence and no dispatch, execution, access or host-change
   authority. */

import { hexBytes } from './ed25519.ts'
import { fail, json } from './http.ts'
import { verifyEnrollmentRenewalSignature } from './managedEnrollmentRenewal.ts'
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

export type ManagedEnrollmentRenewalDeps = ManagedVerifierDeps

const MAX_BODY_BYTES = 16 * 1024
const MAX_RPC_RESPONSE_BYTES = 2 * 1024
const TRANSPORT_FIELDS = ['envelope', 'public_key_hex', 'signature_hex']

export async function handleManagedEnrollmentRenewal(
  req: Request,
  deps: ManagedEnrollmentRenewalDeps,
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
    hexBytes(body.public_key_hex, 32 + 1952) === null ||
    hexBytes(body.signature_hex, 64 + 3309) === null
  ) {
    return fail('bad_request', 400)
  }

  const verified = await verifyEnrollmentRenewalSignature(
    body.envelope,
    body.public_key_hex,
    body.signature_hex,
  )
  if (!verified) return fail('refused', 422)

  const config = verifierRestConfig(deps, 'SENTINEL_ENROLLMENT_VERIFIER_JWT')
  if (!config) return fail('server_misconfigured', 500)
  const renewed = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_renew_enrollment',
    {
      p_org: verified.envelope.tenant_id,
      p_asset: verified.envelope.asset_id,
      p_enrollment: verified.envelope.enrollment_id,
      p_renewal: verified.envelope.renewal_id,
      p_key_fingerprint: verified.envelope.key_fingerprint,
      p_renewal_digest: verified.renewalDigest,
      p_signature_hex: body.signature_hex,
      p_issued_at: verifierTimestamp(verified.envelope.issued_at),
      p_proof_expires_at: verifierTimestamp(verified.envelope.expires_at),
    },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!renewed.ok) return fail('verifier_unavailable', 503)
  if (renewed.data === null) return fail('refused', 422)
  if (typeof renewed.data !== 'object' || Array.isArray(renewed.data)) {
    return fail('verifier_unavailable', 503)
  }
  const outcome = renewed.data as Record<string, unknown>
  if (
    Object.keys(outcome).length !== 2 || outcome.renewal !== verified.envelope.renewal_id ||
    typeof outcome.renewed_through !== 'string' || outcome.renewed_through.length > 64 ||
    Number.isNaN(Date.parse(outcome.renewed_through))
  ) {
    return fail('verifier_unavailable', 503)
  }
  return json({
    status: 'renewed',
    renewal_id: outcome.renewal,
    renewed_through: outcome.renewed_through,
  })
}

export function createManagedEnrollmentRenewalHandler(
  deps: ManagedEnrollmentRenewalDeps,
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
  return (req) => handleManagedEnrollmentRenewal(req, deps, allow)
}

export function liveManagedEnrollmentRenewalDeps(): ManagedEnrollmentRenewalDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
