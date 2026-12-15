/* ADR-0037 canonical command envelope and Ed25519 verification. This module
   verifies cryptographic facts only: signer registry lookup, current tenant
   authority, replay consumption, dispatch and execution remain separate
   server/database duties. */

export const COMMAND_FIELDS = [
  'key_id',
  'command_id',
  'tenant_id',
  'asset_id',
  'enrollment_id',
  'actor_id',
  'grant_id',
  'approval_id',
  'capability',
  'policy_version',
  'parameters_sha256',
  'issued_at',
  'expires_at',
] as const

export type CommandEnvelope = {
  readonly [K in (typeof COMMAND_FIELDS)[number]]: string
}

const CAPABILITIES = new Set([
  'host_firewall',
  'disk_encryption',
  'endpoint_protection',
  'security_patch',
  'backup_protection',
  'certificate_management',
  'dns_filtering',
  'endpoint_containment',
])
const ID = /^[A-Za-z0-9_-]{1,128}$/
const INTEGER = /^[1-9][0-9]{0,14}$/
const DIGEST = /^[0-9a-f]{64}$/
const MAX_LIFETIME_SECONDS = 300
const DOMAIN = 'DUTIVA-SENTINEL-COMMAND-V1'

export function parseCommandEnvelope(value: unknown): CommandEnvelope | null {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return null
  const record = value as Record<string, unknown>
  if (Object.keys(record).length !== COMMAND_FIELDS.length) return null
  for (const field of COMMAND_FIELDS) {
    if (!Object.hasOwn(record, field) || typeof record[field] !== 'string') return null
    const text = record[field] as string
    const pattern = field === 'parameters_sha256'
      ? DIGEST
      : field === 'policy_version' || field === 'issued_at' || field === 'expires_at'
      ? INTEGER
      : ID
    if (!pattern.test(text) || /[\r\n]/.test(text)) return null
  }
  const envelope = Object.fromEntries(
    COMMAND_FIELDS.map((field) => [field, record[field]]),
  ) as CommandEnvelope
  if (!CAPABILITIES.has(envelope.capability)) return null
  const lifetime = Number(envelope.expires_at) - Number(envelope.issued_at)
  if (!Number.isSafeInteger(lifetime) || lifetime <= 0 || lifetime > MAX_LIFETIME_SECONDS) {
    return null
  }
  return envelope
}

export type ExactBytes = Uint8Array<ArrayBuffer>

/** Canonical ASCII LF-delimited bytes, or null for a malformed envelope. */
export function canonicalCommand(value: unknown): ExactBytes | null {
  const envelope = parseCommandEnvelope(value)
  if (!envelope) return null
  return new TextEncoder().encode(
    [DOMAIN, ...COMMAND_FIELDS.map((field) => envelope[field]), ''].join('\n'),
  )
}

function hexBytes(value: unknown, bytes: number): ExactBytes | null {
  if (typeof value !== 'string' || !new RegExp(`^[0-9a-f]{${bytes * 2}}$`).test(value)) return null
  const out = new Uint8Array(bytes)
  for (let i = 0; i < bytes; i++) out[i] = parseInt(value.slice(i * 2, i * 2 + 2), 16)
  return out
}

export async function sha256Hex(bytes: ExactBytes): Promise<string> {
  return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)))
    .map((byte) => byte.toString(16).padStart(2, '0')).join('')
}

export interface VerifiedCommand {
  envelope: CommandEnvelope
  canonical: ExactBytes
  commandDigest: string
}

/** Verifies the exact canonical bytes, payload digest, freshness and Ed25519
    signature. A true result is not replay protection or authorization. */
export async function verifyCommandSignature(
  value: unknown,
  payload: unknown,
  signatureHex: unknown,
  publicKeyHex: unknown,
  now: number,
): Promise<VerifiedCommand | null> {
  const envelope = parseCommandEnvelope(value)
  const canonical = envelope ? canonicalCommand(envelope) : null
  const signature = hexBytes(signatureHex, 64)
  const publicKeyBytes = hexBytes(publicKeyHex, 32)
  const payloadBytes = payload instanceof Uint8Array ? new Uint8Array(payload) : null
  if (!envelope || !canonical || !payloadBytes || !signature || !publicKeyBytes) {
    return null
  }
  if (
    !Number.isSafeInteger(now) || now < Number(envelope.issued_at) ||
    now >= Number(envelope.expires_at)
  ) {
    return null
  }
  if (await sha256Hex(payloadBytes) !== envelope.parameters_sha256) return null
  try {
    const key = await crypto.subtle.importKey('raw', publicKeyBytes, 'Ed25519', false, ['verify'])
    if (!await crypto.subtle.verify('Ed25519', key, signature, canonical)) return null
  } catch {
    return null
  }
  return { envelope, canonical, commandDigest: await sha256Hex(canonical) }
}
