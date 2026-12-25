/* ADR-0037 canonical administrator-authorized enrollment-key rotation. The
   old key authorizes rotation and the new key proves possession; SQL consumes
   the administrator invitation, replay identity and current-state authority.
   Rotation is identity maintenance only, not dispatch, execution or recovery. */

import { type ExactBytes, sha256Hex } from './ed25519.ts'
import { hybridPublicKeyBytes, hybridSignatureBytes, verifyHybrid } from './hybridSignature.ts'

export const ENROLLMENT_ROTATION_FIELDS = [
  'rotation_id',
  'tenant_id',
  'asset_id',
  'enrollment_id',
  'invitation_id',
  'old_key_fingerprint',
  'new_key_fingerprint',
  'token_digest',
  'issued_at',
  'expires_at',
] as const

export type EnrollmentRotationEnvelope = {
  readonly [K in (typeof ENROLLMENT_ROTATION_FIELDS)[number]]: string
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const INTEGER = /^[1-9][0-9]{0,14}$/
const DIGEST = /^[0-9a-f]{64}$/
const MAX_LIFETIME_SECONDS = 300
const DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V2'

export function parseEnrollmentRotationEnvelope(value: unknown): EnrollmentRotationEnvelope | null {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return null
  const record = value as Record<string, unknown>
  if (Object.keys(record).length !== ENROLLMENT_ROTATION_FIELDS.length) return null
  for (const field of ENROLLMENT_ROTATION_FIELDS) {
    if (!Object.hasOwn(record, field) || typeof record[field] !== 'string') return null
    const text = record[field] as string
    const pattern = field === 'issued_at' || field === 'expires_at'
      ? INTEGER
      : field.endsWith('_fingerprint') || field === 'token_digest'
      ? DIGEST
      : UUID
    if (!pattern.test(text) || /[\r\n]/.test(text)) return null
  }
  const envelope = Object.fromEntries(
    ENROLLMENT_ROTATION_FIELDS.map((field) => [field, record[field]]),
  ) as EnrollmentRotationEnvelope
  if (envelope.old_key_fingerprint === envelope.new_key_fingerprint) return null
  const lifetime = Number(envelope.expires_at) - Number(envelope.issued_at)
  if (!Number.isSafeInteger(lifetime) || lifetime <= 0 || lifetime > MAX_LIFETIME_SECONDS) {
    return null
  }
  return envelope
}

/** Canonical ASCII LF-delimited bytes, or null for a malformed envelope. */
export function canonicalEnrollmentRotation(value: unknown): ExactBytes | null {
  const envelope = parseEnrollmentRotationEnvelope(value)
  if (!envelope) return null
  return new TextEncoder().encode(
    [DOMAIN, ...ENROLLMENT_ROTATION_FIELDS.map((field) => envelope[field]), ''].join('\n'),
  )
}

export interface VerifiedEnrollmentRotation {
  envelope: EnrollmentRotationEnvelope
  canonical: ExactBytes
  rotationDigest: string
  oldPublicKeyHex: string
  newPublicKeyHex: string
}

/** Checks whether a well-formed proof is inside its signed freshness window.
    This is separate so SQL can reconcile an exact already admitted retry after
    expiry while refusing a never-admitted stale proof. */
export function enrollmentRotationIsFresh(
  envelope: EnrollmentRotationEnvelope,
  now: number,
): boolean {
  return Number.isSafeInteger(now) && now >= Number(envelope.issued_at) &&
    now < Number(envelope.expires_at)
}

/** Verifies the invitation-secret binding, canonical bytes, both key
    fingerprints and both Ed25519 signatures. A true result is neither
    freshness, replay protection nor current authority; SQL decides those. */
export async function verifyEnrollmentRotationSignatures(
  value: unknown,
  token: unknown,
  oldPublicKeyHex: unknown,
  oldSignatureHex: unknown,
  newPublicKeyHex: unknown,
  newSignatureHex: unknown,
): Promise<VerifiedEnrollmentRotation | null> {
  const envelope = parseEnrollmentRotationEnvelope(value)
  const canonical = envelope ? canonicalEnrollmentRotation(envelope) : null
  const oldPublicKey = hybridPublicKeyBytes(oldPublicKeyHex)
  const oldSignature = hybridSignatureBytes(oldSignatureHex)
  const newPublicKey = hybridPublicKeyBytes(newPublicKeyHex)
  const newSignature = hybridSignatureBytes(newSignatureHex)
  if (
    !envelope || !canonical || typeof token !== 'string' || !/^[0-9a-f]{64}$/.test(token) ||
    !oldPublicKey || !oldSignature || !newPublicKey || !newSignature
  ) return null
  if (await sha256Hex(new TextEncoder().encode(token)) !== envelope.token_digest) return null
  if (await sha256Hex(oldPublicKey.composite) !== envelope.old_key_fingerprint) return null
  if (await sha256Hex(newPublicKey.composite) !== envelope.new_key_fingerprint) return null
  try {
    if (!await verifyHybrid(oldPublicKey, oldSignature, canonical)) return null
    if (!await verifyHybrid(newPublicKey, newSignature, canonical)) return null
  } catch {
    return null
  }
  return {
    envelope,
    canonical,
    rotationDigest: await sha256Hex(canonical),
    oldPublicKeyHex: oldPublicKeyHex as string,
    newPublicKeyHex: newPublicKeyHex as string,
  }
}
