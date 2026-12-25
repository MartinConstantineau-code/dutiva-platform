/* ADR-0037 canonical command envelope and ADR-0039 hybrid Ed25519 +
   ML-DSA-65 verification. This module verifies cryptographic facts only:
   signer registry lookup, current tenant authority, replay consumption,
   dispatch and execution remain separate server/database duties. */

import { type ExactBytes, sha256Hex } from './ed25519.ts'
import { hybridPublicKeyBytes, hybridSignatureBytes, verifyHybrid } from './hybridSignature.ts'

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
const DOMAIN = 'DUTIVA-SENTINEL-COMMAND-V2'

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

/** Canonical ASCII LF-delimited bytes, or null for a malformed envelope. */
export function canonicalCommand(value: unknown): ExactBytes | null {
  const envelope = parseCommandEnvelope(value)
  if (!envelope) return null
  return new TextEncoder().encode(
    [DOMAIN, ...COMMAND_FIELDS.map((field) => envelope[field]), ''].join('\n'),
  )
}

export interface VerifiedCommand {
  envelope: CommandEnvelope
  canonical: ExactBytes
  commandDigest: string
}

/** Verifies the exact canonical bytes, payload digest, freshness and BOTH
    halves of the ADR-0039 hybrid signature. A true result is not replay
    protection or authorization. */
export async function verifyCommandSignature(
  value: unknown,
  payload: unknown,
  signatureHex: unknown,
  publicKeyHex: unknown,
  now: number,
): Promise<VerifiedCommand | null> {
  const envelope = parseCommandEnvelope(value)
  const canonical = envelope ? canonicalCommand(envelope) : null
  const signature = hybridSignatureBytes(signatureHex)
  const publicKey = hybridPublicKeyBytes(publicKeyHex)
  const payloadBytes = payload instanceof Uint8Array ? new Uint8Array(payload) : null
  if (!envelope || !canonical || !payloadBytes || !signature || !publicKey) {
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
    if (!await verifyHybrid(publicKey, signature, canonical)) return null
  } catch {
    return null
  }
  return { envelope, canonical, commandDigest: await sha256Hex(canonical) }
}
