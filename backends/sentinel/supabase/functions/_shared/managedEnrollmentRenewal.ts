/* ADR-0037 canonical enrollment-renewal proof. Renewal is device-key identity
   maintenance only: the proof binds one renewal identity, tenant, asset,
   enrollment, current key fingerprint and whole-second freshness window. It is
   not dispatch, execution or proof of current tenant authority by itself. */

import { type ExactBytes, sha256Hex } from './ed25519.ts'
import { hybridPublicKeyBytes, hybridSignatureBytes, verifyHybrid } from './hybridSignature.ts'

export const ENROLLMENT_RENEWAL_FIELDS = [
  'renewal_id',
  'tenant_id',
  'asset_id',
  'enrollment_id',
  'key_fingerprint',
  'issued_at',
  'expires_at',
] as const

export type EnrollmentRenewalEnvelope = {
  readonly [K in (typeof ENROLLMENT_RENEWAL_FIELDS)[number]]: string
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const INTEGER = /^[1-9][0-9]{0,14}$/
const DIGEST = /^[0-9a-f]{64}$/
const MAX_LIFETIME_SECONDS = 300
const DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V2'

export function parseEnrollmentRenewalEnvelope(value: unknown): EnrollmentRenewalEnvelope | null {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return null
  const record = value as Record<string, unknown>
  if (Object.keys(record).length !== ENROLLMENT_RENEWAL_FIELDS.length) return null
  for (const field of ENROLLMENT_RENEWAL_FIELDS) {
    if (!Object.hasOwn(record, field) || typeof record[field] !== 'string') return null
    const text = record[field] as string
    const pattern = field === 'key_fingerprint'
      ? DIGEST
      : field === 'issued_at' || field === 'expires_at'
      ? INTEGER
      : UUID
    if (!pattern.test(text) || /[\r\n]/.test(text)) return null
  }
  const envelope = Object.fromEntries(
    ENROLLMENT_RENEWAL_FIELDS.map((field) => [field, record[field]]),
  ) as EnrollmentRenewalEnvelope
  const lifetime = Number(envelope.expires_at) - Number(envelope.issued_at)
  if (!Number.isSafeInteger(lifetime) || lifetime <= 0 || lifetime > MAX_LIFETIME_SECONDS) {
    return null
  }
  return envelope
}

/** Canonical ASCII LF-delimited bytes, or null for a malformed envelope. */
export function canonicalEnrollmentRenewal(value: unknown): ExactBytes | null {
  const envelope = parseEnrollmentRenewalEnvelope(value)
  if (!envelope) return null
  return new TextEncoder().encode(
    [DOMAIN, ...ENROLLMENT_RENEWAL_FIELDS.map((field) => envelope[field]), ''].join('\n'),
  )
}

export interface VerifiedEnrollmentRenewal {
  envelope: EnrollmentRenewalEnvelope
  canonical: ExactBytes
  renewalDigest: string
  publicKeyHex: string
}

/** Checks whether a well-formed proof is inside its signed freshness window.
    This is deliberately separate from signature verification: an exact retry
    of an already admitted proof must remain reconcilable by SQL after that
    window, while a never-admitted stale proof is refused by SQL. */
export function enrollmentRenewalIsFresh(
  envelope: EnrollmentRenewalEnvelope,
  now: number,
): boolean {
  return Number.isSafeInteger(now) && now >= Number(envelope.issued_at) &&
    now < Number(envelope.expires_at)
}

/** Verifies canonical bytes, key-fingerprint binding and Ed25519 signature.
    A true result is neither freshness, replay protection nor current
    authority; SQL remains responsible for those stateful decisions. */
export async function verifyEnrollmentRenewalSignature(
  value: unknown,
  publicKeyHex: unknown,
  signatureHex: unknown,
): Promise<VerifiedEnrollmentRenewal | null> {
  const envelope = parseEnrollmentRenewalEnvelope(value)
  const canonical = envelope ? canonicalEnrollmentRenewal(envelope) : null
  const publicKey = hybridPublicKeyBytes(publicKeyHex)
  const signature = hybridSignatureBytes(signatureHex)
  if (!envelope || !canonical || !publicKey || !signature) return null
  if (await sha256Hex(publicKey.composite) !== envelope.key_fingerprint) return null
  try {
    if (!await verifyHybrid(publicKey, signature, canonical)) return null
  } catch {
    return null
  }
  return {
    envelope,
    canonical,
    renewalDigest: await sha256Hex(canonical),
    publicKeyHex: publicKeyHex as string,
  }
}
