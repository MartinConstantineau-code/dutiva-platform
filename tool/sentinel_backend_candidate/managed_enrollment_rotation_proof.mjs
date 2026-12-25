// Candidate for Sentinel's trusted administrator-authorized key-rotation
// validation. No network or database writes; SQL remains authority/replay.
import { sha256hex, hexOf, verifyHybridProof, PUBLIC_KEY_BYTES, SIGNATURE_BYTES } from './hybrid_keys.mjs';
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const INTEGER = /^[1-9][0-9]{0,14}$/;
const DIGEST = /^[0-9a-f]{64}$/;
const FIELDS = ['rotation_id','tenant_id','asset_id','enrollment_id','invitation_id','old_key_fingerprint','new_key_fingerprint','token_digest','issued_at','expires_at'];
const encoder = new TextEncoder();

export function enrollmentRotationMessage(envelope) {
  if (!envelope || typeof envelope !== 'object' || Array.isArray(envelope) ||
      Object.keys(envelope).length !== FIELDS.length) throw new TypeError('invalid rotation envelope');
  for (const field of FIELDS) {
    const value = envelope[field];
    const pattern = field === 'issued_at' || field === 'expires_at' ? INTEGER :
      field.endsWith('_fingerprint') || field === 'token_digest' ? DIGEST : UUID;
    if (typeof value !== 'string' || !pattern.test(value) || /[\r\n]/.test(value)) {
      throw new TypeError('invalid rotation envelope');
    }
  }
  if (envelope.old_key_fingerprint === envelope.new_key_fingerprint) throw new TypeError('invalid rotation keys');
  const lifetime = Number(envelope.expires_at) - Number(envelope.issued_at);
  if (!Number.isSafeInteger(lifetime) || lifetime <= 0 || lifetime > 300) {
    throw new TypeError('invalid rotation freshness');
  }
  return encoder.encode(['DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V2',
    ...FIELDS.map(field => envelope[field])].join('\n') + '\n');
}

export function enrollmentRotationIsFresh(envelope, now) {
  return Number.isSafeInteger(now) && envelope && typeof envelope === 'object' &&
    now >= Number(envelope.issued_at) && now < Number(envelope.expires_at);
}

export async function verifyEnrollmentRotationProof(envelope, token, oldPublicKey, oldSignature, newPublicKey, newSignature) {
  if (typeof token !== 'string' || !DIGEST.test(token) ||
      !(oldPublicKey instanceof Uint8Array) || oldPublicKey.length !== PUBLIC_KEY_BYTES ||
      !(oldSignature instanceof Uint8Array) || oldSignature.length !== SIGNATURE_BYTES ||
      !(newPublicKey instanceof Uint8Array) || newPublicKey.length !== PUBLIC_KEY_BYTES ||
      !(newSignature instanceof Uint8Array) || newSignature.length !== SIGNATURE_BYTES) return null;
  try {
    const canonical = enrollmentRotationMessage(envelope);
    oldPublicKey = new Uint8Array(oldPublicKey);
    oldSignature = new Uint8Array(oldSignature);
    newPublicKey = new Uint8Array(newPublicKey);
    newSignature = new Uint8Array(newSignature);
    if (sha256hex(encoder.encode(token)) !== envelope.token_digest) return null;
    if (sha256hex(oldPublicKey) !== envelope.old_key_fingerprint) return null;
    if (sha256hex(newPublicKey) !== envelope.new_key_fingerprint) return null;
    if (!verifyHybridProof(oldPublicKey, oldSignature, canonical)) return null;
    if (!verifyHybridProof(newPublicKey, newSignature, canonical)) return null;
    return {
      envelope: Object.freeze({...envelope}),
      rotationDigest: sha256hex(canonical),
      oldPublicKeyHex: hexOf(oldPublicKey),
      newPublicKeyHex: hexOf(newPublicKey),
    };
  } catch { return null; }
}
