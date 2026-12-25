import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { generateKeyPairSync, sign } from 'node:crypto';
function hybridKeypair() {
  const ed = generateKeyPairSync('ed25519');
  const ml = generateKeyPairSync('ml-dsa-65');
  const pub = Buffer.concat([
    ed.publicKey.export({format:'der',type:'spki'}).subarray(-32),
    ml.publicKey.export({format:'der',type:'spki'}).subarray(-1952),
  ]);
  return { ed, ml, pub };
}
function hybridSign(kp, message) {
  return Buffer.concat([sign(null, Buffer.from(message), kp.ed.privateKey), sign(null, Buffer.from(message), kp.ml.privateKey)]);
}
import { enrollmentMessage } from './managed_enrollment_proof.mjs';
import { enrollDevice } from './managed_enrollment_service.mjs';
const scope = {organization:'00000000-0000-0000-0000-000000000001',asset:'00000000-0000-0000-0000-000000000002',invitation:'00000000-0000-0000-0000-000000000003'};
const enrollment = '00000000-0000-0000-0000-000000000004';
const hash = v => createHash('sha256').update(v).digest('hex');
async function fixture() {
  const kp = hybridKeypair();
  const token = randomBytes(32).toString('hex');
  const sig = hybridSign(kp, enrollmentMessage(scope, hash(kp.pub), hash(token)));
  return {...scope,token,publicKeyHex:Buffer.from(kp.pub).toString('hex'),signatureHex:Buffer.from(sig).toString('hex')};
}
test('valid proof forwards only exact verified RPC arguments',async()=>{
  const f=await fixture(); let called=0;
  const result=await enrollDevice(f,async args=>{
    called++; assert.deepEqual(args,{p_org:f.organization,p_asset:f.asset,p_invitation:f.invitation,p_token_digest:hash(f.token),p_public_key_hex:f.publicKeyHex});
    return {data:enrollment,error:null};
  });
  assert.equal(called,1); assert.deepEqual(result,{status:'enrolled',enrollment});
});
test('invalid proof or unknown fields never reach database',async()=>{
  const f=await fixture(); let called=0;
  for(const changes of [{token:'a'.repeat(64)},{signatureHex:'0'.repeat(6746)},{asset:scope.invitation},{actor:'other'},{publicKeyHex:'00'}]) {
    assert.deepEqual(await enrollDevice({...f,...changes},async()=>{called++;}),{status:'refused'});
  }
  assert.equal(called,0);
});
test('database refusal remains refusal, not proof success',async()=>{
  const f=await fixture(); assert.deepEqual(await enrollDevice(f,async()=>({data:null,error:null})),{status:'refused'});
});
test('database failure and malformed success never leak details',async()=>{
  const f=await fixture();
  for(const rpc of [async()=>({data:enrollment,error:{message:'secret'}}),async()=>({data:true,error:null}),async()=>{throw Error('secret');}]) {
    assert.deepEqual(await enrollDevice(f,rpc),{status:'unavailable'});
  }
});
test('an exact retry reconciles through database consumption after a lost response',async()=>{
  const f=await fixture(); let consumed=false;
  const rpc=async()=>{if(consumed)return {data:enrollment,error:null}; consumed=true;return {data:enrollment,error:null};};
  assert.deepEqual(await enrollDevice(f,rpc),{status:'enrolled',enrollment});
  assert.deepEqual(await enrollDevice(f,rpc),{status:'enrolled',enrollment});
});
