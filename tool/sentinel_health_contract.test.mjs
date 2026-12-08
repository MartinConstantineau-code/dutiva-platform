// ADR-0037 synthetic signed heartbeat; not proof of security posture.
import assert from 'node:assert/strict';
import { randomBytes, generateKeyPairSync, sign, verify } from 'node:crypto';
import { test } from 'node:test';

const DOMAIN = 'DUTIVA-SENTINEL-HEALTH-FIXTURE-V1';
const states = new Set(['ready','degraded','reconciling']);
function bytes(challenge, state) {
  return Buffer.from(JSON.stringify([DOMAIN,challenge.tenant,challenge.asset,
    challenge.enrollment,challenge.nonce,challenge.expires,state]));
}
class HealthFixture {
  #pending = new Map();
  constructor(directory) { this.directory = directory; }
  issue(tenant,asset,enrollment,now) {
    const challenge = Object.freeze({tenant,asset,enrollment,nonce:randomBytes(32).toString('hex'),expires:now+30});
    this.#pending.set(challenge.nonce,challenge);
    return challenge;
  }
  accept(nonce,state,signature,now) {
    const c = this.#pending.get(nonce);
    if (!c || !Number.isSafeInteger(now) || now < c.expires-30 || now >= c.expires ||
        !states.has(state) || !Buffer.isBuffer(signature) || signature.length!==64) return null;
    const device = this.directory.get(c.enrollment);
    if (!device || device.active!==true || device.tenant!==c.tenant || device.asset!==c.asset ||
        device.key.asymmetricKeyType!=='ed25519' || !verify(null,bytes(c,state),device.key,signature)) return null;
    this.#pending.delete(nonce);
    return {tenant:c.tenant,asset:c.asset,enrollment:c.enrollment,reported:state,securityVerified:false};
  }
}
function fixture() {
  const pair=generateKeyPairSync('ed25519');
  const device={tenant:'t',asset:'a',active:true,key:pair.publicKey};
  const directory=new Map([['e',device]]);
  const health=new HealthFixture(directory), c=health.issue('t','a','e',100);
  const proof=state=>sign(null,bytes(c,state),pair.privateKey);
  return {pair,device,directory,health,c,proof};
}
test('authenticated heartbeat is one-use and never a security verdict',()=>{
  const f=fixture(), sig=f.proof('ready');
  assert.deepEqual(f.health.accept(f.c.nonce,'ready',sig,100),{tenant:'t',asset:'a',enrollment:'e',reported:'ready',securityVerified:false});
  assert.equal(f.health.accept(f.c.nonce,'ready',sig,101),null);
});
test('tampered state, challenge and wrong key rejected',()=>{
  const f=fixture(), other=generateKeyPairSync('ed25519');
  assert.equal(f.health.accept(f.c.nonce,'degraded',f.proof('ready'),100),null);
  assert.equal(f.health.accept('other','ready',f.proof('ready'),100),null);
  assert.equal(f.health.accept(f.c.nonce,'ready',sign(null,bytes(f.c,'ready'),other.privateKey),100),null);
});
test('expiry, future challenge and unknown state rejected',()=>{
  const f=fixture();
  for (const now of [99,130,NaN]) assert.equal(f.health.accept(f.c.nonce,'ready',f.proof('ready'),now),null);
  assert.equal(f.health.accept(f.c.nonce,'verified',f.proof('verified'),100),null);
});
test('fresh enrollment scope, revocation and key rotation checked',()=>{
  const f=fixture(), sig=f.proof('reconciling');
  f.device.active=false; assert.equal(f.health.accept(f.c.nonce,'reconciling',sig,100),null);
  f.device.active=true; f.device.tenant='other'; assert.equal(f.health.accept(f.c.nonce,'reconciling',sig,100),null);
  f.device.tenant='t'; f.device.asset='other'; assert.equal(f.health.accept(f.c.nonce,'reconciling',sig,100),null);
  f.device.asset='a'; f.device.key=generateKeyPairSync('ed25519').publicKey;
  assert.equal(f.health.accept(f.c.nonce,'reconciling',sig,100),null);
});
