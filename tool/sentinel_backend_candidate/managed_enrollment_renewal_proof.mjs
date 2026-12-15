// Candidate for Sentinel's trusted enrollment-renewal proof validation. No
// network or database writes; SQL remains the authority/replay boundary.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const INTEGER = /^[1-9][0-9]{0,14}$/;
const DIGEST = /^[0-9a-f]{64}$/;
const FIELDS = ['renewal_id','tenant_id','asset_id','enrollment_id','key_fingerprint','issued_at','expires_at'];
const encoder = new TextEncoder();
const hex = bytes => Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2, '0')).join('');
const digest = async bytes => hex(await crypto.subtle.digest('SHA-256', bytes));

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
  return encoder.encode(['DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V1',
    ...FIELDS.map(field => envelope[field])].join('\n') + '\n');
}

export function enrollmentRenewalIsFresh(envelope, now) {
  return Number.isSafeInteger(now) && envelope && typeof envelope === 'object' &&
    now >= Number(envelope.issued_at) && now < Number(envelope.expires_at);
}

export async function verifyEnrollmentRenewalProof(envelope, publicKey, signature) {
  if (!(publicKey instanceof Uint8Array) || publicKey.length !== 32 ||
      !(signature instanceof Uint8Array) || signature.length !== 64) return null;
  try {
    const canonical = enrollmentRenewalMessage(envelope);
    publicKey = new Uint8Array(publicKey);
    signature = new Uint8Array(signature);
    const fingerprint = await digest(publicKey);
    if (fingerprint !== envelope.key_fingerprint) return null;
    const key = await crypto.subtle.importKey('raw', publicKey, {name:'Ed25519'}, false, ['verify']);
    if (!await crypto.subtle.verify('Ed25519', key, signature, canonical)) return null;
    return {
      envelope: Object.freeze({...envelope}),
      renewalDigest: await digest(canonical),
      publicKeyHex: hex(publicKey),
    };
  } catch { return null; }
}
