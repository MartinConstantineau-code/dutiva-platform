import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { enrollmentMessage, verifyEnrollmentProof } from './managed_enrollment_proof.mjs';
const scope = {organization:'00000000-0000-0000-0000-000000000001',asset:'00000000-0000-0000-0000-000000000002',invitation:'00000000-0000-0000-0000-000000000003'};
const hash = v => createHash('sha256').update(v).digest('hex');
async function fixture() {
  const pair = await crypto.subtle.generateKey('Ed25519',true,['sign','verify']);
  const pub = new Uint8Array(await crypto.subtle.exportKey('raw',pair.publicKey));
  const token = randomBytes(32).toString('hex');
  const sig = new Uint8Array(await crypto.subtle.sign('Ed25519',pair.privateKey,enrollmentMessage(scope,hash(pub),hash(token))));
  return {pub,sig,token};
}
test('proof binds exact raw public key and returns only digests and public material',async()=>{
  const f=await fixture();
  assert.deepEqual(await verifyEnrollmentProof(scope,f.token,f.pub,f.sig),{keyFingerprint:hash(f.pub),publicKeyHex:Buffer.from(f.pub).toString('hex'),tokenDigest:hash(f.token)});
});
test('tenant, asset and invitation substitutions fail',async()=>{
  const f=await fixture();
  for(const field of Object.keys(scope)) assert.equal(await verifyEnrollmentProof({...scope,[field]:'00000000-0000-0000-0000-000000000009'},f.token,f.pub,f.sig),null);
});
test('wrong key and mutated signature fail',async()=>{
  const f=await fixture(), other=await fixture();
  assert.equal(await verifyEnrollmentProof(scope,f.token,other.pub,f.sig),null);
  f.sig[0]^=1; assert.equal(await verifyEnrollmentProof(scope,f.token,f.pub,f.sig),null);
});
test('malformed proof, token and scope fail closed',async()=>{
  const f=await fixture();
  for(const token of ['', 'a'.repeat(63), 'G'.repeat(64)]) assert.equal(await verifyEnrollmentProof(scope,token,f.pub,f.sig),null);
  assert.equal(await verifyEnrollmentProof(scope,f.token,f.pub.subarray(1),f.sig),null);
  assert.equal(await verifyEnrollmentProof(scope,f.token,f.pub,f.sig.subarray(1)),null);
  assert.equal(await verifyEnrollmentProof({...scope,asset:'bad'},f.token,f.pub,f.sig),null);
});
test('substituted invitation secret fails; valid proof does not consume invitation',async()=>{
  const f=await fixture(), other=randomBytes(32).toString('hex');
  const a=await verifyEnrollmentProof(scope,f.token,f.pub,f.sig), b=await verifyEnrollmentProof(scope,other,f.pub,f.sig);
  assert.equal(b,null);
  assert.deepEqual(await verifyEnrollmentProof(scope,f.token,f.pub,f.sig),a);
});
