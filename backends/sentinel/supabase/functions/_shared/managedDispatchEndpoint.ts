/* Internal dispatcher preflight endpoint. It atomically claims or reconciles
   one command, obtains the exact database work package, verifies its canonical
   signature/payload/freshness/key fingerprints, and rechecks authority
   immediately before answering. `verified_at_recheck` is only evidence about
   that serialized database instant: it is not network dispatch, execution or
   authority at any later time. No execution channel exists here. */

import { hexBytes, sha256Hex } from './ed25519.ts'
import { fail, json } from './http.ts'
import { COMMAND_FIELDS, parseCommandEnvelope, verifyCommandSignature } from './managedCommand.ts'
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
import { rotatingSecrets, secretEqualsAny } from './secretEqual.ts'

export type ManagedDispatchDeps = ManagedVerifierDeps
export type { RateLimiter }
export { minuteLimiter }

const MAX_BODY_BYTES = 1024
const MAX_PARAMETERS_BYTES = 32 * 1024
const MAX_RPC_RESPONSE_BYTES = 96 * 1024
const STRICT_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const TRANSPORT_FIELDS = ['organization_id', 'command_id']
const WORK_FIELDS = [
  'envelope',
  'signature_hex',
  'parameters_hex',
  'device_public_key_hex',
  'device_key_fingerprint',
  'signer_public_key_hex',
  'signer_key_fingerprint',
]
const ENVELOPE_UUID_FIELDS = [
  'command_id',
  'tenant_id',
  'asset_id',
  'enrollment_id',
  'actor_id',
  'grant_id',
  'approval_id',
] as const

function exactKeys(value: Record<string, unknown>, fields: readonly string[]): boolean {
  return Object.keys(value).length === fields.length &&
    fields.every((field) => Object.hasOwn(value, field))
}

export async function handleManagedDispatch(
  req: Request,
  deps: ManagedDispatchDeps,
  allow: RateLimiter,
): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const secrets = rotatingSecrets(
    deps.env('SENTINEL_DISPATCH_SECRET'),
    deps.env('SENTINEL_DISPATCH_SECRET_PREVIOUS'),
  )
  if (!secrets) return fail('server_misconfigured', 500)
  if (!secretEqualsAny(req.headers.get('x-sentinel-dispatch-secret') ?? '', secrets)) {
    return fail('forbidden', 403)
  }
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
  if (!exactKeys(body, TRANSPORT_FIELDS)) return fail('bad_request', 400)
  const organization = body.organization_id
  const command = body.command_id
  if (
    typeof organization !== 'string' || typeof command !== 'string' ||
    !STRICT_UUID.test(organization) || !STRICT_UUID.test(command)
  ) {
    return fail('bad_request', 400)
  }

  const config = verifierRestConfig(deps, 'SENTINEL_DISPATCHER_JWT')
  if (!config) return fail('server_misconfigured', 500)
  const claim = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_begin_dispatch',
    { p_org: organization, p_command: command },
    1024,
  )
  if (!claim.ok) return fail('verifier_unavailable', 503)
  if (claim.data === 'refused' || claim.data === null) return fail('refused', 422)
  if (claim.data !== 'claimed' && claim.data !== 'already_claimed') {
    return fail('verifier_unavailable', 503)
  }

  const workResult = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_dispatch_work',
    { p_org: organization, p_command: command },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!workResult.ok) return fail('verifier_unavailable', 503)
  if (workResult.data === null) return fail('refused', 422)
  if (
    typeof workResult.data !== 'object' || workResult.data === null ||
    Array.isArray(workResult.data)
  ) {
    return fail('verifier_unavailable', 503)
  }
  const work = workResult.data as Record<string, unknown>
  if (!exactKeys(work, WORK_FIELDS)) return fail('verifier_unavailable', 503)

  const envelope = work.envelope
  if (typeof envelope !== 'object' || envelope === null || Array.isArray(envelope)) {
    return fail('verifier_unavailable', 503)
  }
  const envelopeRecord = envelope as Record<string, unknown>
  if (!exactKeys(envelopeRecord, COMMAND_FIELDS)) return fail('verifier_unavailable', 503)
  for (const field of ENVELOPE_UUID_FIELDS) {
    const value = envelopeRecord[field]
    if (typeof value !== 'string' || !STRICT_UUID.test(value)) {
      return fail('verifier_unavailable', 503)
    }
  }
  const parsedEnvelope = parseCommandEnvelope(envelope)
  if (!parsedEnvelope) return fail('verifier_unavailable', 503)
  if (parsedEnvelope.tenant_id !== organization || parsedEnvelope.command_id !== command) {
    return fail('verifier_unavailable', 503)
  }

  if (
    typeof work.parameters_hex !== 'string' || work.parameters_hex.length % 2 !== 0 ||
    work.parameters_hex.length > MAX_PARAMETERS_BYTES * 2 ||
    !/^[0-9a-f]*$/.test(work.parameters_hex)
  ) {
    return fail('verifier_unavailable', 503)
  }
  const payload = hexBytes(work.parameters_hex, work.parameters_hex.length / 2)
  const signature = hexBytes(work.signature_hex, 64 + 3309)
  const signerPublicKey = hexBytes(work.signer_public_key_hex, 32 + 1952)
  const devicePublicKey = hexBytes(work.device_public_key_hex, 32 + 1952)
  if (!payload || !signature || !signerPublicKey || !devicePublicKey) {
    return fail('verifier_unavailable', 503)
  }
  if (
    await sha256Hex(signerPublicKey) !== work.signer_key_fingerprint ||
    await sha256Hex(devicePublicKey) !== work.device_key_fingerprint
  ) {
    return fail('verifier_unavailable', 503)
  }
  const verified = await verifyCommandSignature(
    envelope,
    payload,
    work.signature_hex,
    work.signer_public_key_hex,
    nowSeconds,
  )
  if (!verified) return fail('verifier_unavailable', 503)

  const recheck = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_recheck_execution',
    { p_org: organization, p_command: command },
    1024,
  )
  if (!recheck.ok) return fail('verifier_unavailable', 503)
  if (recheck.data === 'refused' || recheck.data === null) return fail('refused', 422)
  if (recheck.data !== 'ready') return fail('verifier_unavailable', 503)

  return json({ status: 'verified_at_recheck', command_id: command, work })
}

export function createManagedDispatchHandler(
  deps: ManagedDispatchDeps,
): (req: Request) => Promise<Response> {
  const limit = positiveInteger(deps.env('SENTINEL_DISPATCH_RATE_LIMIT_PER_MINUTE'))
  if (!limit) return () => Promise.resolve(fail('server_misconfigured', 500))
  const config = verifierRestConfig(deps, 'SENTINEL_DISPATCHER_JWT')
  if (!config) return () => Promise.resolve(fail('server_misconfigured', 500))
  const allow = combinedMinuteLimiter(
    minuteLimiter(limit),
    rpcMinuteLimiter(
      deps,
      config.restUrl,
      config.jwt,
      'sentinel_dispatcher_rate_limit',
      limit,
    ),
  )
  return (req) => handleManagedDispatch(req, deps, allow)
}

export function liveManagedDispatchDeps(): ManagedDispatchDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
