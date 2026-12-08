// Candidate for Sentinel's trusted enrollment service. No network or database writes.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const HEX = /^[0-9a-f]{64}$/;
const encoder = new TextEncoder();
const hex = bytes => Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2, '0')).join('');
const digest = async bytes => hex(await crypto.subtle.digest('SHA-256', bytes));

export function enrollmentMessage(scope, keyFingerprint, tokenDigest) {
  if (!scope || ![scope.organization, scope.asset, scope.invitation].every(v => typeof v === 'string' && UUID.test(v)) ||
      typeof keyFingerprint !== 'string' || !HEX.test(keyFingerprint) ||
      typeof tokenDigest !== 'string' || !HEX.test(tokenDigest)) throw new TypeError('invalid enrollment scope');
  return encoder.encode(['DUTIVA-SENTINEL-ENROLLMENT-V2', scope.organization, scope.asset,
    scope.invitation, keyFingerprint, tokenDigest].join('\n') + '\n');
}

export async function verifyEnrollmentProof(scope, token, publicKey, signature) {
  // Bind the invitation secret digest to the key proof. The DB still checks
  // token authenticity, expiry and one-time consumption.
  if (typeof token !== 'string' || !HEX.test(token) || !(publicKey instanceof Uint8Array) ||
      publicKey.length !== 32 || !(signature instanceof Uint8Array) || signature.length !== 64) return null;
  try {
    const boundScope = {organization:scope?.organization,asset:scope?.asset,invitation:scope?.invitation};
    publicKey = new Uint8Array(publicKey);
    signature = new Uint8Array(signature);
    const fingerprint = await digest(publicKey);
    const tokenDigest = await digest(encoder.encode(token));
    const key = await crypto.subtle.importKey('raw', publicKey, {name:'Ed25519'}, false, ['verify']);
    if (!await crypto.subtle.verify('Ed25519', key, signature, enrollmentMessage(boundScope, fingerprint, tokenDigest))) return null;
    return { keyFingerprint: fingerprint, publicKeyHex: hex(publicKey), tokenDigest };
  } catch { return null; }
}
