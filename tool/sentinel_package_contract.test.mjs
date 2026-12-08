// Synthetic package bytes only. No real software or host changes.
import assert from 'node:assert/strict';
import { generateKeyPairSync, sign } from 'node:crypto';
import { test } from 'node:test';
import { digest, manifestBytes, inspectPackage } from './sentinel_package_contract.mjs';

function fixture() {
  const pair = generateKeyPairSync('ed25519');
  const artifact = Buffer.from('synthetic artifact, not executable');
  const fields = ['release-a','adapter-a','linux:x64',2,artifact.length,digest(artifact),'host_firewall'];
  const manifest = manifestBytes(fields);
  const signature = sign(null, manifest, pair.privateKey);
  const trustedSigners = new Map([['release-a',{active:true,key:pair.publicKey,packages:new Set(['adapter-a'])}]]);
  return {pair,fields,manifest,artifact,signature,trustedSigners,
    target:{platform:'linux:x64',packageId:'adapter-a',capability:'host_firewall',supported:true},installedRevision:1};
}
function signed(f, fields) {
  const manifest = manifestBytes(fields);
  return {...f,manifest,signature:sign(null,manifest,f.pair.privateKey)};
}

test('valid signature, exact artifact and compatible target',()=>{
  assert.equal(inspectPackage(fixture()),'verified_fixture');
});
test('tampered payload, manifest or signature refused',()=>{
  const f=fixture(), artifact=Buffer.from(f.artifact); artifact[0]^=1;
  assert.equal(inspectPackage({...f,artifact}),'digest_mismatch');
  const fields=[...f.fields]; fields[3]=3;
  assert.equal(inspectPackage({...f,manifest:manifestBytes(fields)}),'untrusted');
  const signature=Buffer.from(f.signature); signature[0]^=1;
  assert.equal(inspectPackage({...f,signature}),'untrusted');
});
test('revoked and wrong signer refused',()=>{
  const f=fixture(), trust=f.trustedSigners.get('release-a');
  trust.active=false; assert.equal(inspectPackage(f),'untrusted');
  trust.active=true; trust.key=generateKeyPairSync('ed25519').publicKey;
  assert.equal(inspectPackage(f),'untrusted');
});
test('signer cannot sign outside package scope',()=>{
  const f=fixture(); f.trustedSigners.get('release-a').packages.clear();
  assert.equal(inspectPackage(f),'untrusted');
});
test('wrong platform, capability, package and support state refused',()=>{
  const f=fixture();
  for (const change of [{platform:'windows:x64'},{platform:'linux:arm64'},{capability:'disk_encryption'}, {packageId:'other'},{supported:false}])
    assert.equal(inspectPackage({...f,target:{...f.target,...change}}),'incompatible');
});
test('same or older revision refused even with valid signature',()=>{
  const f=fixture();
  for (const installedRevision of [2,3,-1,NaN]) assert.equal(inspectPackage({...f,installedRevision}),'not_newer');
  const fields=[...f.fields]; fields[3]=1;
  assert.equal(inspectPackage(signed(f,fields)),'not_newer');
});
test('noncanonical, invalid and unsupported manifests refused',()=>{
  const f=fixture(); const spaced=Buffer.concat([f.manifest,Buffer.from(' ')]);
  assert.equal(inspectPackage({...f,manifest:spaced,signature:sign(null,spaced,f.pair.privateKey)}),'invalid_manifest');
  for (const [i,value] of [[1,'../adapter'],[2,'other:x64'],[3,1.2],[4,1],[5,'invalid'],[6,'arbitrary_shell']]) {
    const fields=[...f.fields]; fields[i]=value;
    assert.equal(inspectPackage(signed(f,fields)),'invalid_manifest');
  }
});
test('empty, oversized and truncated inputs refused',()=>{
  const f=fixture();
  for (const change of [{artifact:Buffer.alloc(0)},{artifact:Buffer.alloc(16*1024*1024+1)},{manifest:Buffer.alloc(4097)},{signature:f.signature.subarray(0,63)}])
    assert.equal(inspectPackage({...f,...change}),'invalid_input');
});
