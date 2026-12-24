// ADR-0037 canonical device-receipt protocol reference. A signed receipt is
// evidence attributed to a device key only, never independent verification.
import assert from 'node:assert/strict';
import { createHash, createPrivateKey, createPublicKey, sign, verify } from 'node:crypto';
import { test } from 'node:test';

const fields = [
  'receipt_id', 'tenant_id', 'command_id', 'asset_id', 'enrollment_id',
  'nonce', 'outcome', 'receipted_at',
];
const outcomes = new Set(['refused', 'succeeded', 'failed', 'partial', 'unknown']);
const id = /^[A-Za-z0-9_-]{1,128}$/;
const integer = /^[1-9][0-9]{0,14}$/;
const hex64 = /^[a-f0-9]{64}$/;

function canonical(envelope) {
  if (Object.keys(envelope).length !== fields.length ||
      fields.some(field => !Object.hasOwn(envelope, field))) {
    throw new Error('unexpected schema');
  }
  for (const field of fields) {
    const value = envelope[field];
    if (typeof value !== 'string') throw new Error('not a string');
    const pattern = field === 'nonce' ? hex64 : field === 'receipted_at' ? integer : id;
    if (!pattern.test(value) || /[\r\n]/.test(value)) throw new Error('invalid field');
  }
  if (!outcomes.has(envelope.outcome)) throw new Error('unknown outcome');
  return Buffer.from(['DUTIVA-SENTINEL-RECEIPT-V1',
    ...fields.map(field => envelope[field]), ''].join('\n'), 'ascii');
}

function sha256(bytes) {
  return createHash('sha256').update(bytes).digest('hex');
}

// This predicate checks only signature and exact canonical bytes. Enrollment
// currency, device-key binding, nonce/receipt consumption, terminal outcome
// rules and independent verification remain separate server duties.
function matchesSignature(envelope, signature, trustedKey) {
  try {
    if (!Buffer.isBuffer(signature) || signature.length !== 64 ||
        trustedKey.asymmetricKeyType !== 'ed25519') return false;
    return verify(null, canonical(envelope), trustedKey, signature);
  } catch {
    return false;
  }
}

// Public synthetic fixture seed. Never provision or trust this key anywhere.
const seed = Buffer.alloc(32, 7);
const privateKey = createPrivateKey({ key: Buffer.concat([
  Buffer.from('302e020100300506032b657004220420', 'hex'), seed,
]), format: 'der', type: 'pkcs8' });
const publicKey = createPublicKey(privateKey);
const envelope = Object.freeze({
  receipt_id: 'receipt-a', tenant_id: 'tenant-a', command_id: 'command-a',
  asset_id: 'asset-a', enrollment_id: 'enrollment-a', nonce: 'a'.repeat(64),
  outcome: 'succeeded', receipted_at: '1400',
});
const signature = sign(null, canonical(envelope), privateKey);
const expectedPublic = 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c';
const expectedSignature = '8b297d5604486afc8a60b0aa75387d71c64b0a6ec8e348a2d030e35c31524acf124c12fece67908a0aa005a16c42aea4657c622e4b31fdb02bd030939318ca0d';
const expectedDigest = '7c4a94dc66a9230813eff23e9492190f0fb7d64aa8b804d78f31ff2828ea6e81';

test('Ed25519 vector, digest and independent public key', () => {
  assert.equal(publicKey.export({ format: 'der', type: 'spki' }).subarray(-32).toString('hex'), expectedPublic);
  assert.equal(signature.toString('hex'), expectedSignature);
  assert.equal(sha256(canonical(envelope)), expectedDigest);
  assert.equal(matchesSignature(envelope, signature, publicKey), true);
});

test('every signed field rejects tampering', () => {
  const changed = { receipt_id: 'receipt-b', tenant_id: 'tenant-b',
    command_id: 'command-b', asset_id: 'asset-b', enrollment_id: 'enrollment-b',
    nonce: 'b'.repeat(64), outcome: 'failed', receipted_at: '1401' };
  for (const field of fields) {
    assert.equal(matchesSignature({ ...envelope, [field]: changed[field] }, signature, publicKey), false, field);
  }
});

test('wrong key, signature and malformed schema rejected', () => {
  const other = createPublicKey(createPrivateKey({ key: Buffer.concat([
    Buffer.from('302e020100300506032b657004220420', 'hex'), Buffer.alloc(32, 255),
  ]), format: 'der', type: 'pkcs8' }));
  assert.equal(matchesSignature(envelope, signature, other), false);
  const bad = Buffer.from(signature); bad[0] ^= 1;
  assert.equal(matchesSignature(envelope, bad, publicKey), false);
  assert.equal(matchesSignature(envelope, signature.subarray(0, 63), publicKey), false);
  for (const change of [{ tenant_id: 'tenant\nother' }, { tenant_id: 'é' },
    { receipted_at: '01' }, { receipted_at: 1400 }, { nonce: 'A'.repeat(64) },
    { outcome: 'verified' }, { extra: 'field' }]) {
    assert.throws(() => canonical({ ...envelope, ...change }));
  }
  const { command_id, ...missing } = envelope;
  assert.throws(() => canonical(missing));
  assert.equal(canonical(Object.fromEntries(Object.entries(envelope).reverse())).toString('hex'), canonical(envelope).toString('hex'));
});

test('signature verification is neither replay protection nor verification', () => {
  assert.equal(matchesSignature(envelope, signature, publicKey), true);
  assert.equal(matchesSignature(envelope, signature, publicKey), true);
});
