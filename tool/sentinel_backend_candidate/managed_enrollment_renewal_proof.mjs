// Candidate for Sentinel's trusted enrollment-renewal proof validation. No
// network or database writes; SQL remains the authority/replay boundary.
import { sha256hex, hexOf, verifyHybridProof, PUBLIC_KEY_BYTES, SIGNATURE_BYTES } from './hybrid_keys.mjs';
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const INTEGER = /^[1-9][0-9]{0,14}$/;
const DIGEST = /^[0-9a-f]{64}$/;
const FIELDS = ['renewal_id','tenant_id','asset_id','enrollment_id','key_fingerprint','issued_at','expires_at'];
const encoder = new TextEncoder();

export function enrollmentRenewalMessage(envelope) {
  if (!envelope || typeof envelope !== 'object' || Array.isArray(envelope) ||
      Object.keys(envelope).length !== FIELDS.length) throw new TypeError('invalid renewal envelope');
  for (const field of FIELDS) {
    const value = envelope[field];
    const pattern = field === 'key_fingerprint' ? DIGEST :
      field === 'issued_at' || field === 'expires_at' ? INTEGER : UUID;
    if (typeof value !== 'string' || !pattern.test(value) || /[\r\n]/.test(value)) {
      throw new TypeError('invalid renewal envelope');
    }
  }
  const lifetime = Number(envelope.expires_at) - Number(envelope.issued_at);
  if (!Number.isSafeInteger(lifetime) || lifetime <= 0 || lifetime > 300) {
    throw new TypeError('invalid renewal freshness');
  }
  return encoder.encode(['DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V2',
    ...FIELDS.map(field => envelope[field])].join('\n') + '\n');
}

export function enrollmentRenewalIsFresh(envelope, now) {
  return Number.isSafeInteger(now) && envelope && typeof envelope === 'object' &&
    now >= Number(envelope.issued_at) && now < Number(envelope.expires_at);
}

export async function verifyEnrollmentRenewalProof(envelope, publicKey, signature) {
  if (!(publicKey instanceof Uint8Array) || publicKey.length !== PUBLIC_KEY_BYTES ||
      !(signature instanceof Uint8Array) || signature.length !== SIGNATURE_BYTES) return null;
  try {
    const canonical = enrollmentRenewalMessage(envelope);
    publicKey = new Uint8Array(publicKey);
    signature = new Uint8Array(signature);
    const fingerprint = sha256hex(publicKey);
    if (fingerprint !== envelope.key_fingerprint) return null;
    if (!verifyHybridProof(publicKey, signature, canonical)) return null;
    return {
      envelope: Object.freeze({...envelope}),
      renewalDigest: sha256hex(canonical),
      publicKeyHex: hexOf(publicKey),
    };
  } catch { return null; }
}
