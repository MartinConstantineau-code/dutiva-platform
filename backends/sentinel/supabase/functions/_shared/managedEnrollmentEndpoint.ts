/* Device enrollment verification endpoint. The one-use invitation token is
   the enrollment authority; the V2 Ed25519 proof only proves control of the
   device key being enrolled. This endpoint creates an inert enrollment record
   and no execution, access or host-change authority. */

import { hexBytes } from './ed25519.ts'
import { fail, json } from './http.ts'
import { verifyEnrollmentProof } from './managedEnrollment.ts'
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
} from './managedVerifierTransport.ts'

export type ManagedEnrollmentDeps = ManagedVerifierDeps

const MAX_BODY_BYTES = 16 * 1024
const MAX_RPC_RESPONSE_BYTES = 2 * 1024
const STRICT_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const TRANSPORT_FIELDS = [
  'organization',
  'asset',
  'invitation',
  'token',
  'publicKeyHex',
  'signatureHex',
]

export async function handleManagedEnrollment(
  req: Request,
  deps: ManagedEnrollmentDeps,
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
    !TRANSPORT_FIELDS.every((field) => Object.hasOwn(body, field))
  ) {
    return fail('bad_request', 400)
  }
  for (const field of ['organization', 'asset', 'invitation']) {
    const value = body[field]
    if (typeof value !== 'string' || !STRICT_UUID.test(value)) return fail('bad_request', 400)
  }

  if (
    typeof body.token !== 'string' || !/^[0-9a-f]{64}$/.test(body.token) ||
    hexBytes(body.publicKeyHex, 32 + 1952) === null ||
    hexBytes(body.signatureHex, 64 + 3309) === null
  ) {
    return fail('bad_request', 400)
  }
  const scope = {
    organization: body.organization,
    asset: body.asset,
    invitation: body.invitation,
  }
  const verified = await verifyEnrollmentProof(
    scope,
    body.token,
    body.publicKeyHex,
    body.signatureHex,
  )
  if (!verified) return fail('refused', 422)

  const config = verifierRestConfig(deps, 'SENTINEL_ENROLLMENT_VERIFIER_JWT')
  if (!config) return fail('server_misconfigured', 500)
  const consumed = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_consume_invite',
    {
      p_org: body.organization,
      p_asset: body.asset,
      p_invitation: body.invitation,
      p_token_digest: verified.tokenDigest,
      p_public_key_hex: verified.publicKeyHex,
    },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!consumed.ok) return fail('verifier_unavailable', 503)
  if (consumed.data === null) return fail('refused', 422)
  if (typeof consumed.data !== 'string' || !STRICT_UUID.test(consumed.data)) {
    return fail('verifier_unavailable', 503)
  }
  const expiry = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_enrollment_expiry',
    {
      p_org: body.organization,
      p_asset: body.asset,
      p_enrollment: consumed.data,
    },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!expiry.ok) return fail('verifier_unavailable', 503)
  if (
    typeof expiry.data !== 'string' || expiry.data.length > 64 ||
    Number.isNaN(Date.parse(expiry.data))
  ) {
    return fail('verifier_unavailable', 503)
  }
  return json({
    status: 'enrolled',
    enrollment_id: consumed.data,
    enrolled_through: expiry.data,
  })
}

export function createManagedEnrollmentHandler(
  deps: ManagedEnrollmentDeps,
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
  return (req) => handleManagedEnrollment(req, deps, allow)
}

export function liveManagedEnrollmentDeps(): ManagedEnrollmentDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
