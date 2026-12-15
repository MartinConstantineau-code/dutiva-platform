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
test('fixed cross-runtime proof vector',async()=>{
  const fixedPublic=Buffer.from('0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d','hex');
  const fixedSignature=Buffer.from('053b9740b6129afa30a1d41191e21cbd5c6f477bdbf0cfc2be82c15b1eff3f56ef771dce5eb3ee295047cec4dc29f3af7a1539b97b963104ca1f6f576dfee908','hex');
  const fixedToken='a'.repeat(64);
  assert.deepEqual(await verifyEnrollmentProof(scope,fixedToken,new Uint8Array(fixedPublic),new Uint8Array(fixedSignature)),{
    keyFingerprint:'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207',
    publicKeyHex:fixedPublic.toString('hex'),
    tokenDigest:'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb',
  });
  assert.equal(hash(enrollmentMessage(scope,'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207','ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb')),'e4b814332ed8cde8612e912a7d50a8f28abe6fc29b9ffa6e2a085cc57366a7e8');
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
