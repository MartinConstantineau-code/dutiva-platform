import { test } from 'node:test';
import assert from 'node:assert/strict';
import { enrollmentRenewalIsFresh, enrollmentRenewalMessage, verifyEnrollmentRenewalProof } from './managed_enrollment_renewal_proof.mjs';

const org='00000000-0000-0000-0000-000000000001';
const asset='00000000-0000-0000-0000-000000000002';
const enrollment='00000000-0000-0000-0000-000000000003';
const renewal='00000000-0000-0000-0000-000000000301';
const publicKeyHex='0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d';
const fingerprint='ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207';
const signatureHex='4102d54e323b840a88f6a8796f3ebfd2719db7ec3318f610c74215aa0c7f1e8dcda6eb3d3063be9541eca47b234a09f835cb48d3059a3b9a004c203620e0210c';
const envelope=Object.freeze({renewal_id:renewal,tenant_id:org,asset_id:asset,enrollment_id:enrollment,key_fingerprint:fingerprint,issued_at:'1000',expires_at:'1300'});
const pub=Buffer.from(publicKeyHex,'hex');
const sig=Buffer.from(signatureHex,'hex');

test('fixed cross-runtime renewal proof vector',async()=>{
  const result=await verifyEnrollmentRenewalProof(envelope,new Uint8Array(pub),new Uint8Array(sig));
  assert.equal(result.renewalDigest,'8676b77030cebfc779732052dfd7d36aae0fad30304e78a1cc41531223ae356e');
  assert.equal(result.publicKeyHex,publicKeyHex);
  assert.equal(Buffer.from(enrollmentRenewalMessage(envelope)).toString(),
    'DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V1\n'+renewal+'\n'+org+'\n'+asset+'\n'+enrollment+'\n'+fingerprint+'\n1000\n1300\n');
});

test('tenant asset enrollment key timestamp and signature substitutions fail',async()=>{
  const cases=[
    {...envelope,renewal_id:'00000000-0000-0000-0000-000000000309'},
    {...envelope,tenant_id:'00000000-0000-0000-0000-000000000009'},
    {...envelope,asset_id:'00000000-0000-0000-0000-000000000009'},
    {...envelope,enrollment_id:'00000000-0000-0000-0000-000000000009'},
    {...envelope,key_fingerprint:'0'.repeat(64)},
    {...envelope,issued_at:'1001'},
    {...envelope,expires_at:'1299'},
  ];
  for(const changed of cases) assert.equal(await verifyEnrollmentRenewalProof(changed,new Uint8Array(pub),new Uint8Array(sig)),null);
  const mutated=Buffer.from(sig); mutated[0]^=1;
  assert.equal(await verifyEnrollmentRenewalProof(envelope,new Uint8Array(pub),new Uint8Array(mutated)),null);
});

test('malformed shape, oversized lifetime and freshness boundaries fail closed',async()=>{
  for(const changed of [
    {...envelope,extra:true},
    {...envelope,tenant_id:'A0000000-0000-0000-0000-000000000001'},
    {...envelope,expires_at:'1301'},
    {...envelope,issued_at:'1000.0'},
  ]) assert.equal(await verifyEnrollmentRenewalProof(changed,new Uint8Array(pub),new Uint8Array(sig)),null);
  assert.equal(enrollmentRenewalIsFresh(envelope,1100),true);
  assert.equal(enrollmentRenewalIsFresh(envelope,999),false);
  assert.equal(enrollmentRenewalIsFresh(envelope,1300),false);
  assert.equal(await verifyEnrollmentRenewalProof(envelope,new Uint8Array(pub).subarray(1),new Uint8Array(sig)),null);
});
