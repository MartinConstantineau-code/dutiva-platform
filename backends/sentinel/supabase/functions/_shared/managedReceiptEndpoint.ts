/* Device signed-receipt verification endpoint. The device Ed25519 signature
   is the caller proof; SQL still decides enrollment currency, exact retry,
   nonce consumption and terminal outcomes. A receipt is evidence only, never
   independent verification or proof that a host state changed. */

import { hexBytes, sha256Hex } from './ed25519.ts'
import { fail, json } from './http.ts'
import {
  parseReceiptEnvelope,
  unverifiedReceiptDigest,
  verifyReceiptSignature,
} from './managedReceipt.ts'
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

export type ManagedReceiptDeps = ManagedVerifierDeps

const MAX_BODY_BYTES = 8 * 1024
const MAX_RPC_RESPONSE_BYTES = 4 * 1024
const STRICT_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const ENVELOPE_UUID_FIELDS = [
  'receipt_id',
  'tenant_id',
  'command_id',
  'asset_id',
  'enrollment_id',
] as const
const TRANSPORT_FIELDS = ['envelope', 'signature_hex']

export async function handleManagedReceipt(
  req: Request,
  deps: ManagedReceiptDeps,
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
  const envelope = body.envelope
  if (typeof envelope !== 'object' || envelope === null || Array.isArray(envelope)) {
    return fail('bad_request', 400)
  }
  for (const field of ENVELOPE_UUID_FIELDS) {
    const value = (envelope as Record<string, unknown>)[field]
    if (typeof value !== 'string' || !STRICT_UUID.test(value)) return fail('bad_request', 400)
  }
  const parsedEnvelope = parseReceiptEnvelope(envelope)
  if (!parsedEnvelope || hexBytes(body.signature_hex, 64 + 3309) === null) {
    return fail('bad_request', 400)
  }
  /* SQL owns freshness, but this cheap upper bound rejects impossible future
     timestamps before lookup and before JavaScript Date conversion. */
  if (Number(parsedEnvelope.receipted_at) > nowSeconds + 300) return fail('refused', 422)

  const config = verifierRestConfig(deps, 'SENTINEL_RECEIPT_VERIFIER_JWT')
  if (!config) return fail('server_misconfigured', 500)
  const device = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_receipt_device_key',
    {
      p_org: parsedEnvelope.tenant_id,
      p_command: parsedEnvelope.command_id,
    },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!device.ok) return fail('verifier_unavailable', 503)
  if (!Array.isArray(device.data) || device.data.length > 1) {
    return fail('verifier_unavailable', 503)
  }
  if (device.data.length === 0) return fail('refused', 422)
  const keyRow = device.data[0] as Record<string, unknown>
  if (typeof keyRow.public_key_hex !== 'string' || typeof keyRow.key_fingerprint !== 'string') {
    return fail('verifier_unavailable', 503)
  }
  const publicKeyBytes = hexBytes(keyRow.public_key_hex, 32 + 1952)
  if (!publicKeyBytes || await sha256Hex(publicKeyBytes) !== keyRow.key_fingerprint) {
    return fail('verifier_unavailable', 503)
  }

  let verified = await verifyReceiptSignature(
    envelope,
    body.signature_hex,
    keyRow.public_key_hex,
  )
  let deviceKeyFingerprint = keyRow.key_fingerprint
  if (!verified) {
    /* Rotation must not erase acknowledgement of evidence already recorded
       under the prior key. The exact immutable receipt row is the only lookup
       key; a retired key still cannot add a new receipt because SQL performs
       its current-key check after exact reconciliation. */
    const receiptDigest = await unverifiedReceiptDigest(envelope)
    if (!receiptDigest) return fail('bad_request', 400)
    const exactKey = await verifierRpc(
      deps,
      config.restUrl,
      config.jwt,
      'sentinel_managed_receipt_exact_key',
      {
        p_org: parsedEnvelope.tenant_id,
        p_command: parsedEnvelope.command_id,
        p_receipt: parsedEnvelope.receipt_id,
        p_nonce: parsedEnvelope.nonce,
        p_receipt_digest: receiptDigest,
        p_outcome: parsedEnvelope.outcome,
        p_signature_hex: body.signature_hex,
        p_receipted_at: verifierTimestamp(parsedEnvelope.receipted_at),
      },
      MAX_RPC_RESPONSE_BYTES,
    )
    if (!exactKey.ok) return fail('verifier_unavailable', 503)
    if (!Array.isArray(exactKey.data) || exactKey.data.length > 1) {
      return fail('verifier_unavailable', 503)
    }
    if (exactKey.data.length === 1) {
      const exactRow = exactKey.data[0] as Record<string, unknown>
      if (
        typeof exactRow.public_key_hex !== 'string' ||
        typeof exactRow.key_fingerprint !== 'string'
      ) {
        return fail('verifier_unavailable', 503)
      }
      const exactPublicKeyBytes = hexBytes(exactRow.public_key_hex, 32 + 1952)
      if (
        !exactPublicKeyBytes || await sha256Hex(exactPublicKeyBytes) !== exactRow.key_fingerprint
      ) {
        return fail('verifier_unavailable', 503)
      }
      verified = await verifyReceiptSignature(
        envelope,
        body.signature_hex,
        exactRow.public_key_hex,
      )
      if (verified) deviceKeyFingerprint = exactRow.key_fingerprint
    }
  }
  if (!verified) return fail('refused', 422)

  const recorded = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_record_receipt',
    {
      p_org: verified.envelope.tenant_id,
      p_command: verified.envelope.command_id,
      p_receipt: verified.envelope.receipt_id,
      p_nonce: verified.envelope.nonce,
      p_receipt_digest: verified.receiptDigest,
      p_outcome: verified.envelope.outcome,
      p_signature_hex: body.signature_hex,
      p_device_key_fingerprint: deviceKeyFingerprint,
      p_receipted_at: verifierTimestamp(verified.envelope.receipted_at),
    },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!recorded.ok) return fail('verifier_unavailable', 503)
  if (recorded.data === null) return fail('refused', 422)
  if (
    typeof recorded.data !== 'string' || !STRICT_UUID.test(recorded.data) ||
    recorded.data !== verified.envelope.receipt_id
  ) {
    return fail('verifier_unavailable', 503)
  }
  return json({ status: 'recorded', receipt_id: recorded.data })
}

export function createManagedReceiptHandler(
  deps: ManagedReceiptDeps,
): (req: Request) => Promise<Response> {
  const limit = positiveInteger(deps.env('SENTINEL_RECEIPT_RATE_LIMIT_PER_MINUTE'))
  if (!limit) return () => Promise.resolve(fail('server_misconfigured', 500))
  const config = verifierRestConfig(deps, 'SENTINEL_RECEIPT_VERIFIER_JWT')
  if (!config) return () => Promise.resolve(fail('server_misconfigured', 500))
  const allow = combinedMinuteLimiter(
    minuteLimiter(limit),
    rpcMinuteLimiter(
      deps,
      config.restUrl,
      config.jwt,
      'sentinel_receipt_rate_limit',
      limit,
    ),
  )
  return (req) => handleManagedReceipt(req, deps, allow)
}

export function liveManagedReceiptDeps(): ManagedReceiptDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
