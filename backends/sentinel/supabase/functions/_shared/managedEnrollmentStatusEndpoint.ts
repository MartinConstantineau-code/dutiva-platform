/* Enrollment-status verification endpoint. The device signs one fresh
   read-only status request for its already enrolled key. The endpoint returns
   exact scoped control facts only: no dispatch, execution, access, renewal or
   host-change authority. */

import { hexBytes } from './ed25519.ts'
import { fail, json } from './http.ts'
import {
  enrollmentStatusIsFresh,
  verifyEnrollmentStatusSignature,
} from './managedEnrollmentStatus.ts'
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

export type ManagedEnrollmentStatusDeps = ManagedVerifierDeps

const MAX_BODY_BYTES = 16 * 1024
const MAX_RPC_RESPONSE_BYTES = 2 * 1024
const TRANSPORT_FIELDS = ['envelope', 'public_key_hex', 'signature_hex']
const ENROLLMENT_STATES = new Set(['active', 'expired', 'revoked'])
const ORGANIZATION_STATES = new Set(['active', 'deletion_requested'])
const ASSET_STATES = new Set(['active', 'archived', 'unsupported'])

export async function handleManagedEnrollmentStatus(
  req: Request,
  deps: ManagedEnrollmentStatusDeps,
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

  const verified = await verifyEnrollmentStatusSignature(
    body.envelope,
    body.public_key_hex,
    body.signature_hex,
  )
  if (!verified) return fail('refused', 422)
  if (!enrollmentStatusIsFresh(verified.envelope, nowSeconds)) return fail('refused', 422)

  const config = verifierRestConfig(deps, 'SENTINEL_ENROLLMENT_VERIFIER_JWT')
  if (!config) return fail('server_misconfigured', 500)
  const outcome = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_enrollment_status_poll',
    {
      p_org: verified.envelope.tenant_id,
      p_asset: verified.envelope.asset_id,
      p_enrollment: verified.envelope.enrollment_id,
      p_status: verified.envelope.status_id,
      p_key_fingerprint: verified.envelope.key_fingerprint,
      p_status_digest: verified.statusDigest,
      p_issued_at: verifierTimestamp(verified.envelope.issued_at),
      p_proof_expires_at: verifierTimestamp(verified.envelope.expires_at),
    },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!outcome.ok) return fail('verifier_unavailable', 503)
  if (outcome.data === null) return fail('refused', 422)
  if (typeof outcome.data !== 'object' || Array.isArray(outcome.data)) {
    return fail('verifier_unavailable', 503)
  }
  const status = outcome.data as Record<string, unknown>
  if (
    Object.keys(status).length !== 5 || status.status_id !== verified.envelope.status_id ||
    typeof status.enrollment_state !== 'string' ||
    !ENROLLMENT_STATES.has(status.enrollment_state) ||
    typeof status.organization_state !== 'string' ||
    !ORGANIZATION_STATES.has(status.organization_state) ||
    typeof status.asset_state !== 'string' || !ASSET_STATES.has(status.asset_state) ||
    typeof status.enrolled_through !== 'string' || status.enrolled_through.length > 64 ||
    Number.isNaN(Date.parse(status.enrolled_through))
  ) {
    return fail('verifier_unavailable', 503)
  }
  return json({
    status: 'enrollment_status',
    status_id: status.status_id,
    enrollment_state: status.enrollment_state,
    organization_state: status.organization_state,
    asset_state: status.asset_state,
    enrolled_through: status.enrolled_through,
  })
}

export function createManagedEnrollmentStatusHandler(
  deps: ManagedEnrollmentStatusDeps,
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
  return (req) => handleManagedEnrollmentStatus(req, deps, allow)
}

export function liveManagedEnrollmentStatusDeps(): ManagedEnrollmentStatusDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
