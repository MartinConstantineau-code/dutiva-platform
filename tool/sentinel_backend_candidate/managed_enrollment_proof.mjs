// Candidate for Sentinel's trusted enrollment service. No network or database writes.
import { sha256hex, hexOf, verifyHybridProof, PUBLIC_KEY_BYTES, SIGNATURE_BYTES } from './hybrid_keys.mjs';
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const HEX = /^[0-9a-f]{64}$/;
const encoder = new TextEncoder();

export function enrollmentMessage(scope, keyFingerprint, tokenDigest) {
  if (!scope || ![scope.organization, scope.asset, scope.invitation].every(v => typeof v === 'string' && UUID.test(v)) ||
      typeof keyFingerprint !== 'string' || !HEX.test(keyFingerprint) ||
      typeof tokenDigest !== 'string' || !HEX.test(tokenDigest)) throw new TypeError('invalid enrollment scope');
  return encoder.encode(['DUTIVA-SENTINEL-ENROLLMENT-V3', scope.organization, scope.asset,
    scope.invitation, keyFingerprint, tokenDigest].join('\n') + '\n');
}

export async function verifyEnrollmentProof(scope, token, publicKey, signature) {
  // ADR-0039: the proof verifies only as a hybrid composite. The DB still
  // checks token authenticity, expiry and one-time consumption.
  if (typeof token !== 'string' || !HEX.test(token) || !(publicKey instanceof Uint8Array) ||
      publicKey.length !== PUBLIC_KEY_BYTES || !(signature instanceof Uint8Array) || signature.length !== SIGNATURE_BYTES) return null;
  try {
    const boundScope = {organization:scope?.organization,asset:scope?.asset,invitation:scope?.invitation};
    publicKey = new Uint8Array(publicKey);
    signature = new Uint8Array(signature);
    const fingerprint = sha256hex(publicKey);
    const tokenDigest = sha256hex(encoder.encode(token));
    if (!verifyHybridProof(publicKey, signature, enrollmentMessage(boundScope, fingerprint, tokenDigest))) return null;
    return { keyFingerprint: fingerprint, publicKeyHex: hexOf(publicKey), tokenDigest };
  } catch { return null; }
}
