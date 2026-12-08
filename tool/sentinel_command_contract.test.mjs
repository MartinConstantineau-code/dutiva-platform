// ADR-0037 protocol reference and interoperability tests only.
// No networking, device control, production key storage or command dispatch.
import assert from 'node:assert/strict';
import { createHash, createPrivateKey, createPublicKey, sign, verify } from 'node:crypto';
import { test } from 'node:test';

const fields = [
  'key_id', 'command_id', 'tenant_id', 'asset_id', 'enrollment_id',
  'actor_id', 'grant_id', 'approval_id', 'capability', 'policy_version',
  'parameters_sha256', 'issued_at', 'expires_at',
];
const capabilities = new Set(['host_firewall', 'disk_encryption',
  'endpoint_protection', 'security_patch', 'backup_protection',
  'certificate_management', 'dns_filtering', 'endpoint_containment']);
const id = /^[A-Za-z0-9_-]{1,128}$/;
const integer = /^[1-9][0-9]{0,14}$/;
const digest = /^[a-f0-9]{64}$/;
const maxLifetime = 300; // proposed protocol limit, not a deployed setting

function canonical(envelope) {
  if (Object.keys(envelope).length !== fields.length ||
      fields.some(field => !Object.hasOwn(envelope, field))) {
    throw new Error('unexpected schema');
  }
  for (const field of fields) {
    const value = envelope[field];
    if (typeof value !== 'string') throw new Error('not a string');
    const pattern = field === 'parameters_sha256' ? digest :
      ['policy_version', 'issued_at', 'expires_at'].includes(field) ? integer : id;
    if (!pattern.test(value) || /[\r\n]/.test(value)) throw new Error('invalid field');
  }
  if (!capabilities.has(envelope.capability)) throw new Error('unknown capability');
  const lifetime = Number(envelope.expires_at) - Number(envelope.issued_at);
  if (lifetime <= 0 || lifetime > maxLifetime) throw new Error('invalid lifetime');
  return Buffer.from(['DUTIVA-SENTINEL-COMMAND-V1',
    ...fields.map(field => envelope[field]), ''].join('\n'), 'ascii');
}

function sha256(bytes) {
  return createHash('sha256').update(bytes).digest('hex');
}

// This predicate checks signature, bytes and freshness only. It deliberately
// cannot grant permission; trust anchors, tenant enrollment, current grants,
// revocation and durable one-use admission remain separate server duties.
function matchesSignature(envelope, payload, signature, trustedKey, now) {
  try {
    if (!Number.isSafeInteger(now) || now < Number(envelope.issued_at) ||
        now >= Number(envelope.expires_at) || !Buffer.isBuffer(signature) ||
        signature.length !== 64 || trustedKey.asymmetricKeyType !== 'ed25519' ||
        !Buffer.isBuffer(payload) || sha256(payload) !== envelope.parameters_sha256) {
      return false;
    }
    return verify(null, canonical(envelope), trustedKey, signature);
  } catch {
    return false;
  }
}

// Public synthetic fixture seed. Never provision or trust this key anywhere.
const seed = Buffer.from('000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f', 'hex');
const privateKey = createPrivateKey({ key: Buffer.concat([
  Buffer.from('302e020100300506032b657004220420', 'hex'), seed,
]), format: 'der', type: 'pkcs8' });
const publicKey = createPublicKey(privateKey);
const payload = Buffer.from('{"fixture":"firewall-policy-A"}', 'utf8');
const envelope = Object.freeze({
  key_id: 'fixture-key', command_id: 'command-a', tenant_id: 'tenant-a',
  asset_id: 'asset-a', enrollment_id: 'enrollment-a', actor_id: 'actor-a',
  grant_id: 'grant-a', approval_id: 'approval-a', capability: 'host_firewall',
  policy_version: '1', parameters_sha256: sha256(payload),
  issued_at: '1000', expires_at: '1300',
});
const signature = sign(null, canonical(envelope), privateKey);

// Fixed vector checked against an independent Python/OpenSSL implementation.
const expectedPublic = '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8';
const expectedSignature = '27e02f4a04eec9ad98083bd90aab1ebea9c3c2d5e1b53aac0c9d5d3cd2184b8eecbf8241c2906f33bc048d86a7a7747a8e662fc499561220138c1852c2b7dc02';

test('Ed25519 vector, independent public key and signature', () => {
  assert.equal(publicKey.export({ format: 'der', type: 'spki' }).subarray(-32).toString('hex'), expectedPublic);
  assert.equal(signature.toString('hex'), expectedSignature);
  assert.equal(matchesSignature(envelope, payload, signature, publicKey, 1000), true);
});

test('every signed field rejects tampering', () => {
  const changed = { key_id: 'key-b', command_id: 'command-b', tenant_id: 'tenant-b',
    asset_id: 'asset-b', enrollment_id: 'enrollment-b', actor_id: 'actor-b',
    grant_id: 'grant-b', approval_id: 'approval-b', capability: 'disk_encryption',
    policy_version: '2', parameters_sha256: 'a'.repeat(64), issued_at: '1001', expires_at: '1299' };
  for (const field of fields) {
    assert.equal(matchesSignature({ ...envelope, [field]: changed[field] }, payload, signature, publicKey, 1100), false, field);
  }
});

test('wrong key, payload and signature rejected', () => {
  const other = createPublicKey(createPrivateKey({ key: Buffer.concat([
    Buffer.from('302e020100300506032b657004220420', 'hex'), Buffer.alloc(32, 255),
  ]), format: 'der', type: 'pkcs8' }));
  assert.equal(matchesSignature(envelope, payload, signature, other, 1100), false);
  assert.equal(matchesSignature(envelope, Buffer.from('modified'), signature, publicKey, 1100), false);
  const bad = Buffer.from(signature); bad[0] ^= 1;
  assert.equal(matchesSignature(envelope, payload, bad, publicKey, 1100), false);
  assert.equal(matchesSignature(envelope, payload, signature.subarray(0, 63), publicKey, 1100), false);
});

test('freshness uses a half-open interval', () => {
  for (const now of [999, 1300, 1301, NaN, 1000.5]) {
    assert.equal(matchesSignature(envelope, payload, signature, publicKey, now), false);
  }
  assert.equal(matchesSignature(envelope, payload, signature, publicKey, 1299), true);
});

test('canonical schema rejects ambiguity and excess lifetime', () => {
  for (const change of [{ tenant_id: 'tenant\nother' }, { tenant_id: 'tenant\n' },
    { tenant_id: 'é' }, { policy_version: '01' }, { policy_version: 1 },
    { expires_at: '1301' }, { expires_at: '1000' }, { capability: 'unknown' },
    { extra: 'field' }]) {
    assert.throws(() => canonical({ ...envelope, ...change }));
  }
  const { grant_id, ...missing } = envelope;
  assert.throws(() => canonical(missing));
  assert.equal(canonical(Object.fromEntries(Object.entries(envelope).reverse())).toString('hex'), canonical(envelope).toString('hex'));
});

test('signature verification is not replay protection', () => {
  // A valid signature can be checked twice; the production ledger must
  // separately consume the command and approval once, transactionally.
  assert.equal(matchesSignature(envelope, payload, signature, publicKey, 1100), true);
  assert.equal(matchesSignature(envelope, payload, signature, publicKey, 1100), true);
});

// Shared only by the isolated integration fixture.
export { canonical, sha256, matchesSignature };
