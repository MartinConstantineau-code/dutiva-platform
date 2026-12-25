// ADR-0039 hybrid key helpers: composite Ed25519 + ML-DSA-65 material. A proof
// verifies only when both primitive signatures verify; stripping either half
// fails closed. No classical-only verification path exists.
import { createHash, createPublicKey, verify } from 'node:crypto';

export const PUBLIC_KEY_BYTES = 32 + 1952;
export const SIGNATURE_BYTES = 64 + 3309;
const ED_SPKI_PREFIX = Buffer.from('302a300506032b6570032100', 'hex');
const ML_SPKI_PREFIX = Buffer.from('308207b2300b0609608648016503040312038207a100', 'hex');

export const sha256hex = bytes => createHash('sha256').update(bytes).digest('hex');
export const hexOf = bytes => Buffer.from(bytes).toString('hex');

export function hybridPublicKey(raw) {
  if (!(raw instanceof Uint8Array) || raw.length !== PUBLIC_KEY_BYTES) return null;
  try {
    return {
      ed25519: createPublicKey({ key: Buffer.concat([ED_SPKI_PREFIX, Buffer.from(raw.subarray(0, 32))]), format: 'der', type: 'spki' }),
      mlDsa65: createPublicKey({ key: Buffer.concat([ML_SPKI_PREFIX, Buffer.from(raw.subarray(32))]), format: 'der', type: 'spki' }),
    };
  } catch { return null; }
}

export function verifyHybridProof(rawPublicKey, rawSignature, message) {
  if (!(rawSignature instanceof Uint8Array) || rawSignature.length !== SIGNATURE_BYTES) return false;
  const key = hybridPublicKey(rawPublicKey);
  if (!key) return false;
  try {
    const ed = verify(null, Buffer.from(message), key.ed25519, Buffer.from(rawSignature.subarray(0, 64)));
    const ml = verify(null, Buffer.from(message), key.mlDsa65, Buffer.from(rawSignature.subarray(64)));
    return ed && ml;
  } catch { return false; }
}
