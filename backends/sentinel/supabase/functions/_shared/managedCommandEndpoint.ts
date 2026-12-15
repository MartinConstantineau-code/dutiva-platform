/* Internal signed-command admission endpoint. The shared secret authenticates
   only the internal dispatch/signing service caller; the Ed25519 signature,
   tenant-scoped registry and SQL admission transaction remain separate trust
   checks. This endpoint never executes anything. */

import type { FetchImpl } from './deps.ts'
import { hexBytes, sha256Hex } from './ed25519.ts'
import { fail, json } from './http.ts'
import { parseCommandEnvelope, verifyCommandSignature } from './managedCommand.ts'
import { secretEquals } from './secretEqual.ts'

export interface ManagedCommandDeps {
  env: (name: string) => string | undefined
  fetch: FetchImpl
  now?: () => number
}

export type RateLimiter = (nowSeconds: number) => boolean

const MAX_BODY_BYTES = 80 * 1024
const MAX_PARAMETERS_BYTES = 32 * 1024
const MAX_RPC_RESPONSE_BYTES = 16 * 1024
const STRICT_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const ENVELOPE_UUID_FIELDS = [
  'command_id',
  'tenant_id',
  'asset_id',
  'enrollment_id',
  'actor_id',
  'grant_id',
  'approval_id',
] as const
const TRANSPORT_FIELDS = ['plan_id', 'envelope', 'parameters_hex', 'signature_hex']

/** A small instance-local fixed-minute limiter. It is a defensive ceiling,
    not the still-undecided production rollout budget or distributed rate
    limit. */
export function minuteLimiter(limit: number): RateLimiter {
  let minute = -1
  let count = 0
  return (nowSeconds) => {
    const current = Math.floor(nowSeconds / 60)
    if (current !== minute) {
      minute = current
      count = 0
    }
    count += 1
    return count <= limit
  }
}

function positiveInteger(value: string | undefined): number | null {
  if (!value || !/^[1-9][0-9]{0,8}$/.test(value)) return null
  const parsed = Number(value)
  return Number.isSafeInteger(parsed) ? parsed : null
}

async function readLimitedBody(
  body: ReadableStream<Uint8Array> | null,
  max: number,
): Promise<Uint8Array | null> {
  if (!body) return new Uint8Array()
  const reader = body.getReader()
  const chunks: Uint8Array[] = []
  let total = 0
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) break
      total += value.byteLength
      if (total > max) {
        await reader.cancel()
        return null
      }
      chunks.push(value)
    }
  } catch {
    return null
  }
  const out = new Uint8Array(total)
  let offset = 0
  for (const chunk of chunks) {
    out.set(chunk, offset)
    offset += chunk.byteLength
  }
  return out
}

async function readRequest(req: Request, max: number): Promise<Uint8Array | null> {
  const length = req.headers.get('content-length')
  if (length !== null && (!/^[0-9]+$/.test(length) || Number(length) > max)) return null
  return await readLimitedBody(req.body, max)
}

async function responseJsonLimited(
  res: Response,
  max: number,
): Promise<{ ok: true; data: unknown } | { ok: false }> {
  const bytes = await readLimitedBody(res.body, max)
  if (!bytes) return { ok: false }
  try {
    return { ok: true, data: JSON.parse(new TextDecoder().decode(bytes)) }
  } catch {
    return { ok: false }
  }
}

function rpcUrl(restUrl: string, name: string): string {
  return `${restUrl.replace(/\/+$/, '')}/rpc/${name}`
}

async function verifierRpc(
  deps: ManagedCommandDeps,
  restUrl: string,
  jwt: string,
  name: string,
  args: Record<string, unknown>,
): Promise<{ ok: true; data: unknown } | { ok: false }> {
  let res: Response
  try {
    res = await deps.fetch(rpcUrl(restUrl, name), {
      method: 'POST',
      headers: {
        apikey: jwt,
        Authorization: `Bearer ${jwt}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(args),
      redirect: 'error',
      signal: AbortSignal.timeout(5000),
    })
  } catch {
    return { ok: false }
  }
  if (!res.ok) {
    await res.body?.cancel()
    return { ok: false }
  }
  return await responseJsonLimited(res, MAX_RPC_RESPONSE_BYTES)
}

function restConfig(deps: ManagedCommandDeps): { restUrl: string; jwt: string } | null {
  const base = deps.env('SUPABASE_REST_URL') ??
    (deps.env('SUPABASE_URL') ? `${deps.env('SUPABASE_URL')!.replace(/\/+$/, '')}/rest/v1` : '')
  const jwt = deps.env('SENTINEL_COMMAND_VERIFIER_JWT') ?? ''
  if (!base || !jwt) return null
  return { restUrl: base, jwt }
}

function timestamp(seconds: string): string {
  return new Date(Number(seconds) * 1000).toISOString()
}

export async function handleManagedCommand(
  req: Request,
  deps: ManagedCommandDeps,
  allow: RateLimiter,
): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const secret = deps.env('SENTINEL_COMMAND_SECRET') ?? ''
  if (!secret) return fail('server_misconfigured', 500)
  if (!secretEquals(req.headers.get('x-sentinel-command-secret') ?? '', secret)) {
    return fail('forbidden', 403)
  }
  const nowSeconds = Math.floor((deps.now?.() ?? Date.now()) / 1000)
  if (!allow(nowSeconds)) return fail('rate_limited', 429)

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
  if (typeof body.plan_id !== 'string' || !STRICT_UUID.test(body.plan_id)) {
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
  const parsedEnvelope = parseCommandEnvelope(envelope)
  if (!parsedEnvelope || hexBytes(body.signature_hex, 64) === null) {
    return fail('bad_request', 400)
  }
  if (
    typeof body.parameters_hex !== 'string' || body.parameters_hex.length % 2 !== 0 ||
    body.parameters_hex.length > MAX_PARAMETERS_BYTES * 2 ||
    !/^[0-9a-f]*$/.test(body.parameters_hex)
  ) {
    return fail('bad_request', 400)
  }
  const payload = hexBytes(body.parameters_hex, body.parameters_hex.length / 2)
  if (!payload) return fail('bad_request', 400)

  const config = restConfig(deps)
  if (!config) return fail('server_misconfigured', 500)
  const signer = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_signer_key',
    {
      p_org: parsedEnvelope.tenant_id,
      p_key_id: parsedEnvelope.key_id,
    },
  )
  if (!signer.ok) return fail('verifier_unavailable', 503)
  if (!Array.isArray(signer.data) || signer.data.length > 1) {
    return fail('verifier_unavailable', 503)
  }
  if (signer.data.length === 0) return fail('refused', 422)
  const keyRow = signer.data[0] as Record<string, unknown>
  if (typeof keyRow.public_key_hex !== 'string' || typeof keyRow.key_fingerprint !== 'string') {
    return fail('verifier_unavailable', 503)
  }
  const publicKeyBytes = hexBytes(keyRow.public_key_hex, 32)
  if (!publicKeyBytes || await sha256Hex(publicKeyBytes) !== keyRow.key_fingerprint) {
    return fail('verifier_unavailable', 503)
  }

  const verified = await verifyCommandSignature(
    envelope,
    payload,
    body.signature_hex,
    keyRow.public_key_hex,
    nowSeconds,
  )
  if (!verified) return fail('refused', 422)

  /* The nonce is the command digest itself. It is not a secret: uniqueness is
     the replay property, and deriving it makes a lost-response retry exact. */
  const admission = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_admit_command',
    {
      p_org: verified.envelope.tenant_id,
      p_plan: body.plan_id,
      p_command: verified.envelope.command_id,
      p_asset: verified.envelope.asset_id,
      p_enrollment: verified.envelope.enrollment_id,
      p_actor: verified.envelope.actor_id,
      p_grant: verified.envelope.grant_id,
      p_approval: verified.envelope.approval_id,
      p_capability: verified.envelope.capability,
      p_policy_version: Number(verified.envelope.policy_version),
      p_parameters_digest: verified.envelope.parameters_sha256,
      p_signer_key_id: verified.envelope.key_id,
      p_nonce: verified.commandDigest,
      p_command_digest: verified.commandDigest,
      p_signature_hex: body.signature_hex,
      p_signer_key_fingerprint: keyRow.key_fingerprint,
      p_issued_at: timestamp(verified.envelope.issued_at),
      p_expires_at: timestamp(verified.envelope.expires_at),
    },
  )
  if (!admission.ok) return fail('verifier_unavailable', 503)
  if (admission.data === null) return fail('refused', 422)
  if (typeof admission.data !== 'string' || !STRICT_UUID.test(admission.data)) {
    return fail('verifier_unavailable', 503)
  }
  return json({ status: 'admitted', command_id: admission.data })
}

export function createManagedCommandHandler(
  deps: ManagedCommandDeps,
): (req: Request) => Promise<Response> {
  const limit = positiveInteger(deps.env('SENTINEL_COMMAND_RATE_LIMIT_PER_MINUTE'))
  if (!limit) return () => Promise.resolve(fail('server_misconfigured', 500))
  const allow = minuteLimiter(limit)
  return (req) => handleManagedCommand(req, deps, allow)
}

export function liveManagedCommandDeps(): ManagedCommandDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
