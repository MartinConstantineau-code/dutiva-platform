// ADR-0037 integration fixture: synthetic operations only, no host changes.
import assert from 'node:assert/strict';
import { generateKeyPairSync, sign, verify, createPublicKey } from 'node:crypto';
import { test } from 'node:test';
import { canonical, sha256, matchesSignature } from './sentinel_command_contract.test.mjs';
import { fixture, issue, redeem, deviceRequest, offboard, atomic, hash, publicBytes } from './sentinel_enrollment_contract.test.mjs';

function setup(t) {
  const db = fixture(t);
  const agent = generateKeyPairSync('ed25519');
  const request = deviceRequest(issue(db), agent);
  const enrollment = redeem(db, request);
  assert.ok(enrollment);
  const signer = { ed: generateKeyPairSync('ed25519'), ml: generateKeyPairSync('ml-dsa-65') };
  const payload = Buffer.from('{"fixture":"firewall"}');
  const env = { key_id:'signer-a', command_id:'command-a', tenant_id:'tenant-a',
    asset_id:'asset-a', enrollment_id:enrollment, actor_id:'admin-a', grant_id:'grant-a',
    approval_id:'approval-a', capability:'host_firewall', policy_version:'1',
    parameters_sha256:sha256(payload), issued_at:'1000', expires_at:'1300' };
  db.exec(`CREATE TABLE signer(tenant TEXT,id TEXT,key BLOB,active INTEGER,PRIMARY KEY(tenant,id));
    CREATE TABLE consent(tenant TEXT,id TEXT,actor TEXT,active INTEGER,expires INTEGER,PRIMARY KEY(tenant,id));
    CREATE TABLE approved(tenant TEXT,id TEXT,bytes BLOB,PRIMARY KEY(tenant,id));
    CREATE TABLE runs(tenant TEXT,command TEXT,approval TEXT,bytes BLOB,state TEXT,
      PRIMARY KEY(tenant,command),UNIQUE(tenant,approval));`);
  const signerBlob = Buffer.concat([
    signer.ed.publicKey.export({ format: 'der', type: 'spki' }),
    signer.ml.publicKey.export({ format: 'der', type: 'spki' }),
  ]);
  db.prepare('INSERT INTO signer VALUES(?,?,?,1)').run(env.tenant_id,env.key_id,signerBlob);
  db.prepare('INSERT INTO consent VALUES(?,?,?,1,?)').run(env.tenant_id,env.grant_id,env.actor_id,1300);
  db.prepare('INSERT INTO approved VALUES(?,?,?)').run(env.tenant_id,env.approval_id,canonical(env));
  const hybridSignature = Buffer.concat([
    sign(null,canonical(env),signer.ed.privateKey),
    sign(null,canonical(env),signer.ml.privateKey),
  ]);
  return {db,agent,signer,payload,env,signature:hybridSignature};
}

// Trust anchor is looked up by tenant and signer ID, not supplied by caller.
// All authorization facts are synthetic; transaction runs in one local DB.
function current(db, env, payload, signature, now) {
  try {
    const key = db.prepare('SELECT key FROM signer WHERE tenant=? AND id=? AND active=1').get(env.tenant_id,env.key_id);
    if (!key) return false;
    const blob = Buffer.from(key.key);
    const trusted = {
      ed25519: createPublicKey({ key: blob.subarray(0, 44), type: 'spki', format: 'der' }),
      mlDsa65: createPublicKey({ key: blob.subarray(44), type: 'spki', format: 'der' }),
    };
    if (!matchesSignature(env,payload,signature,trusted,now)) return false;
    const approval = db.prepare('SELECT bytes FROM approved WHERE tenant=? AND id=?').get(env.tenant_id,env.approval_id);
    if (!approval || !Buffer.from(approval.bytes).equals(canonical(env))) return false;
    return !!db.prepare(`SELECT 1 FROM devices d JOIN consent c ON c.tenant=d.tenant
      JOIN admins a ON a.tenant=c.tenant AND a.actor=c.actor
      WHERE d.tenant=? AND d.asset=? AND d.id=? AND d.state='active'
      AND c.id=? AND c.actor=? AND c.active=1 AND c.expires>? AND a.active=1`)
      .get(env.tenant_id,env.asset_id,env.enrollment_id,env.grant_id,env.actor_id,now);
  } catch { return false; }
}

function admit(f, now=1100) {
  const {db,env,payload,signature}=f;
  return atomic(db,()=>{
    if (!current(db,env,payload,signature,now)) return false;
    return db.prepare('INSERT INTO runs VALUES(?,?,?,?,?) ON CONFLICT DO NOTHING')
      .run(env.tenant_id,env.command_id,env.approval_id,canonical(env),'admitted').changes===1;
  });
}

function begin(f, now=1100) {
  const {db,env,payload,signature}=f;
  return atomic(db,()=>{
    if (!current(db,env,payload,signature,now)) return false;
    return db.prepare("UPDATE runs SET state='applying' WHERE tenant=? AND command=? AND bytes=? AND state='admitted'")
      .run(env.tenant_id,env.command_id,canonical(env)).changes===1;
  });
}

const receipt = env => Buffer.from(JSON.stringify(['DUTIVA-SENTINEL-RECEIPT-FIXTURE-V1',sha256(canonical(env)),'reported_success']));
function report(f, key, signature) {
  const {db,env}=f;
  return atomic(db,()=>{
    const device=db.prepare("SELECT key_hash FROM devices WHERE tenant=? AND asset=? AND id=? AND state='active'")
      .get(env.tenant_id,env.asset_id,env.enrollment_id);
    if (!device || device.key_hash!==hash(publicBytes(key)) || !verify(null,receipt(env),key,signature)) return false;
    return db.prepare("UPDATE runs SET state='awaiting_verification' WHERE tenant=? AND command=? AND bytes=? AND state='applying'")
      .run(env.tenant_id,env.command_id,canonical(env)).changes===1;
  });
}

function state(f) { return f.db.prepare('SELECT state FROM runs').get()?.state; }

test('integrated enrollment, signature and admission; receipt is not verification', t=>{
  const f=setup(t);
  assert.equal(admit(f),true); assert.equal(admit(f),false);
  assert.equal(begin(f),true); assert.equal(begin(f),false);
  const proof=sign(null,receipt(f.env),f.agent.privateKey);
  assert.equal(report(f,f.agent.publicKey,proof),true);
  assert.equal(report(f,f.agent.publicKey,proof),false);
  assert.equal(state(f),'awaiting_verification');
});

test('even a validly re-signed modified command needs exact approval',t=>{
  const f=setup(t);
  f.env.command_id='different'; f.signature=Buffer.concat([
    sign(null,canonical(f.env),f.signer.ed.privateKey),
    sign(null,canonical(f.env),f.signer.ml.privateKey),
  ]);
  assert.equal(admit(f),false); assert.equal(state(f),undefined);
});

test('signer revocation and grant revocation prevent dispatch',t=>{
  const f=setup(t); assert.equal(admit(f),true);
  f.db.exec('UPDATE signer SET active=0'); assert.equal(begin(f),false);
  f.db.exec('UPDATE signer SET active=1; UPDATE consent SET active=0');
  assert.equal(begin(f),false); assert.equal(state(f),'admitted');
});

test('offboard after admission prevents dispatch and old enrollment cannot inherit approval',t=>{
  const f=setup(t); assert.equal(admit(f),true);
  assert.equal(offboard(f.db,'tenant-a','asset-a','admin-a'),true);
  assert.ok(redeem(f.db,deviceRequest(issue(f.db))));
  assert.equal(begin(f),false); assert.equal(state(f),'admitted');
});

test('expiry after admission prevents dispatch',t=>{
  const f=setup(t); assert.equal(admit(f),true);
  assert.equal(begin(f,1300),false);
});

test('foreign receipt key and offboarded device receipt rejected',t=>{
  const f=setup(t); assert.equal(admit(f),true); assert.equal(begin(f),true);
  const other=generateKeyPairSync('ed25519');
  assert.equal(report(f,other.publicKey,sign(null,receipt(f.env),other.privateKey)),false);
  assert.equal(offboard(f.db,'tenant-a','asset-a','admin-a'),true);
  assert.equal(report(f,f.agent.publicKey,sign(null,receipt(f.env),f.agent.privateKey)),false);
  assert.equal(state(f),'applying');
});
