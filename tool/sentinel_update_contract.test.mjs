// Synthetic packages and isolated temporary database only.
import assert from 'node:assert/strict';
import { generateKeyPairSync, sign } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { digest, manifestBytes } from './sentinel_package_contract.mjs';
import { UpdateLedger } from './sentinel_update_contract.mjs';

function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(),'sentinel-update-'));
  const path = join(dir,'updates.sqlite');
  const ledgers = [];
  const open = () => { const l = new UpdateLedger(path); ledgers.push(l); return l; };
  t.after(() => { for (const l of ledgers) l.close(); rmSync(dir,{recursive:true,force:true}); });
  const pair = generateKeyPairSync('ed25519');
  const target = {platform:'linux:x64',packageId:'adapter-a',capability:'host_firewall',supported:true};
  const trustedSigners = new Map([['release-a',{active:true,key:pair.publicKey,packages:new Set(['adapter-a'])}]]);
  function pkg(revision, value='synthetic fixture') {
    const artifact = Buffer.from(value);
    const manifest = manifestBytes(['release-a',target.packageId,target.platform,revision,artifact.length,digest(artifact),target.capability]);
    return {artifact,manifest,signature:sign(null,manifest,pair.privateKey),target,trustedSigners};
  }
  return {open,pkg,target,trustedSigners};
}

test('signed package is staged, not installed until independent observation', t => {
  const f=fixture(t), l=f.open(), p=f.pkg(2);
  assert.equal(l.stage(p),true); assert.equal(l.status(f.target).installed,0);
  assert.equal(l.observeFixture(f.target,2,digest(p.artifact),true),false);
  assert.equal(l.beginFixture(p),true); assert.equal(l.beginFixture(p),false);
  assert.equal(l.observeFixture(f.target,2,digest(p.artifact),true),true);
  assert.equal(l.status(f.target).installed,2);
});
test('persistent floor rejects same or older signed package across connections',t=>{
  const f=fixture(t), l=f.open(), p=f.pkg(2);
  l.stage(p); l.beginFixture(p); l.observeFixture(f.target,2,digest(p.artifact),true);
  const r=f.open(); assert.equal(r.stage(f.pkg(1)),false); assert.equal(r.stage(p),false);
  assert.equal(r.stage(f.pkg(3)),true); assert.equal(r.status(f.target).installed,2);
});
test('restart marks interrupted apply unknown and blocks new update',t=>{
  const f=fixture(t), l=f.open(), p=f.pkg(2);
  l.stage(p); l.beginFixture(p); const r=f.open();
  assert.equal(r.recoverAfterRestart(),1); assert.equal(r.recoverAfterRestart(),0);
  assert.equal(r.status(f.target).state,'unknown'); assert.equal(r.stage(f.pkg(3)),false);
  assert.equal(r.beginFixture(p),false);
  assert.equal(r.observeFixture(f.target,2,digest(p.artifact),true),true);
  assert.equal(r.stage(f.pkg(3)),true);
});
test('revoked signer prevents begin after staging',t=>{
  const f=fixture(t), l=f.open(), p=f.pkg(2);
  assert.equal(l.stage(p),true); f.trustedSigners.get('release-a').active=false;
  assert.equal(l.beginFixture(p),false); assert.equal(l.status(f.target).state,'staged');
});
test('different validly signed bytes cannot replace staged package',t=>{
  const f=fixture(t), l=f.open(), p=f.pkg(2);
  l.stage(p); assert.equal(l.beginFixture(f.pkg(2,'different')),false);
  assert.equal(l.beginFixture(f.pkg(3)),false); assert.equal(l.beginFixture(p),true);
});
test('wrong digest, scope, revision or synthetic source cannot settle update',t=>{
  const f=fixture(t), l=f.open(), p=f.pkg(2); l.stage(p); l.beginFixture(p);
  assert.equal(l.observeFixture(f.target,2,'a'.repeat(64),true),false);
  assert.equal(l.observeFixture(f.target,3,digest(p.artifact),true),false);
  assert.equal(l.observeFixture({...f.target,packageId:'other'},2,digest(p.artifact),true),false);
  assert.equal(l.observeFixture(f.target,2,digest(p.artifact),false),false);
  assert.equal(l.status(f.target).state,'applying');
});
