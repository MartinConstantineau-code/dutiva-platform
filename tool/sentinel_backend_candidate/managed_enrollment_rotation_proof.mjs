// Candidate for Sentinel's trusted administrator-authorized key-rotation
// validation. No network or database writes; SQL remains authority/replay.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const INTEGER = /^[1-9][0-9]{0,14}$/;
const DIGEST = /^[0-9a-f]{64}$/;
const FIELDS = ['rotation_id','tenant_id','asset_id','enrollment_id','invitation_id','old_key_fingerprint','new_key_fingerprint','token_digest','issued_at','expires_at'];
const encoder = new TextEncoder();
const hex = bytes => Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2, '0')).join('');
const digest = async bytes => hex(await crypto.subtle.digest('SHA-256', bytes));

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
  return encoder.encode(['DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V1',
    ...FIELDS.map(field => envelope[field])].join('\n') + '\n');
}

export function enrollmentRotationIsFresh(envelope, now) {
  return Number.isSafeInteger(now) && envelope && typeof envelope === 'object' &&
    now >= Number(envelope.issued_at) && now < Number(envelope.expires_at);
}

export async function verifyEnrollmentRotationProof(envelope, token, oldPublicKey, oldSignature, newPublicKey, newSignature) {
  if (typeof token !== 'string' || !DIGEST.test(token) ||
      !(oldPublicKey instanceof Uint8Array) || oldPublicKey.length !== 32 ||
      !(oldSignature instanceof Uint8Array) || oldSignature.length !== 64 ||
      !(newPublicKey instanceof Uint8Array) || newPublicKey.length !== 32 ||
      !(newSignature instanceof Uint8Array) || newSignature.length !== 64) return null;
  try {
    const canonical = enrollmentRotationMessage(envelope);
    oldPublicKey = new Uint8Array(oldPublicKey);
    oldSignature = new Uint8Array(oldSignature);
    newPublicKey = new Uint8Array(newPublicKey);
    newSignature = new Uint8Array(newSignature);
    if (await digest(encoder.encode(token)) !== envelope.token_digest) return null;
    if (await digest(oldPublicKey) !== envelope.old_key_fingerprint) return null;
    if (await digest(newPublicKey) !== envelope.new_key_fingerprint) return null;
    const oldKey = await crypto.subtle.importKey('raw', oldPublicKey, {name:'Ed25519'}, false, ['verify']);
    if (!await crypto.subtle.verify('Ed25519', oldKey, oldSignature, canonical)) return null;
    const newKey = await crypto.subtle.importKey('raw', newPublicKey, {name:'Ed25519'}, false, ['verify']);
    if (!await crypto.subtle.verify('Ed25519', newKey, newSignature, canonical)) return null;
    return {
      envelope: Object.freeze({...envelope}),
      rotationDigest: await digest(canonical),
      oldPublicKeyHex: hex(oldPublicKey),
      newPublicKeyHex: hex(newPublicKey),
    };
  } catch { return null; }
}
