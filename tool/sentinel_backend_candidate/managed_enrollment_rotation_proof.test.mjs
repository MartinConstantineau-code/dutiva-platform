import { test } from 'node:test';
import assert from 'node:assert/strict';
import { enrollmentRotationIsFresh, enrollmentRotationMessage, verifyEnrollmentRotationProof } from './managed_enrollment_rotation_proof.mjs';

const org='00000000-0000-0000-0000-000000000001';
const asset='00000000-0000-0000-0000-000000000002';
const enrollment='00000000-0000-0000-0000-000000000003';
const invitation='00000000-0000-0000-0000-000000000004';
const rotation='00000000-0000-0000-0000-000000000501';
const token='a'.repeat(64);
const tokenDigest='ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb';
const oldPublicKeyHex='0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d';
const oldFingerprint='ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207';
const newPublicKeyHex='91a28a0b74381593a4d9469579208926afc8ad82c8839b7644359b9eba9a4b3a';
const newFingerprint='defe6330f78fcc11efd0fb28614f0d29d7b60d6e66c25c1c5b0f98fe505fc8bb';
const oldSignatureHex='16e2722b8e54338c9fb94ff4d851ea393f903094a2393dd7380573afa73fc3bba31395901c1635b0085623cf357e06ac8a5ace6cc67e89584f2d86ebb7b1c907';
const newSignatureHex='847e81c6d819f9b92398009b5d320fe962a31380137b9e593b7c3356c575ec18877bd01e0c2438506a84d38252f2c98de552e0cb90ae7d3102bede03c943f30d';
const envelope=Object.freeze({rotation_id:rotation,tenant_id:org,asset_id:asset,enrollment_id:enrollment,invitation_id:invitation,old_key_fingerprint:oldFingerprint,new_key_fingerprint:newFingerprint,token_digest:tokenDigest,issued_at:'1000',expires_at:'1300'});
const oldPub=Buffer.from(oldPublicKeyHex,'hex');
const newPub=Buffer.from(newPublicKeyHex,'hex');
const oldSig=Buffer.from(oldSignatureHex,'hex');
const newSig=Buffer.from(newSignatureHex,'hex');
const verify=(env=envelope,secret=token,op=oldPub,os=oldSig,np=newPub,ns=newSig)=>verifyEnrollmentRotationProof(env,secret,new Uint8Array(op),new Uint8Array(os),new Uint8Array(np),new Uint8Array(ns));

test('fixed cross-runtime rotation proof vector',async()=>{
  const result=await verify();
  assert.equal(result.rotationDigest,'003bbc9f9b720b16f569e9958cbdb478d68dbdf37f8ac273e83bb58eebc52b23');
  assert.equal(result.oldPublicKeyHex,oldPublicKeyHex);
  assert.equal(result.newPublicKeyHex,newPublicKeyHex);
  assert.equal(Buffer.from(enrollmentRotationMessage(envelope)).toString(),
    'DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V1\n'+rotation+'\n'+org+'\n'+asset+'\n'+enrollment+'\n'+invitation+'\n'+oldFingerprint+'\n'+newFingerprint+'\n'+tokenDigest+'\n1000\n1300\n');
});

test('tenant invitation key token timestamp and signature substitutions fail',async()=>{
  for(const changed of [
    {...envelope,rotation_id:'00000000-0000-0000-0000-000000000509'},
    {...envelope,tenant_id:'00000000-0000-0000-0000-000000000009'},
    {...envelope,invitation_id:'00000000-0000-0000-0000-000000000009'},
    {...envelope,token_digest:'0'.repeat(64)},
    {...envelope,issued_at:'1001'},
    {...envelope,expires_at:'1299'},
  ]) assert.equal(await verify(changed),null);
  assert.equal(await verify(envelope,'b'.repeat(64)),null);
  const mutatedOld=Buffer.from(oldSig); mutatedOld[0]^=1;
  const mutatedNew=Buffer.from(newSig); mutatedNew[0]^=1;
  assert.equal(await verify(envelope,token,oldPub,mutatedOld,newPub,newSig),null);
  assert.equal(await verify(envelope,token,oldPub,oldSig,newPub,mutatedNew),null);
});

test('malformed shape key reuse oversized lifetime and freshness boundaries fail closed',async()=>{
  for(const changed of [
    {...envelope,extra:true},
    {...envelope,tenant_id:'A0000000-0000-0000-0000-000000000001'},
    {...envelope,new_key_fingerprint:oldFingerprint},
    {...envelope,expires_at:'1301'},
    {...envelope,issued_at:'1000.0'},
  ]) assert.equal(await verify(changed),null);
  assert.equal(enrollmentRotationIsFresh(envelope,1100),true);
  assert.equal(enrollmentRotationIsFresh(envelope,999),false);
  assert.equal(enrollmentRotationIsFresh(envelope,1300),false);
  assert.equal(await verify(envelope,token,oldPub.subarray(1),oldSig,newPub,newSig),null);
});
