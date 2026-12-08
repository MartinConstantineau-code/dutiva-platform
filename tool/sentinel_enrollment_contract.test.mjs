// ADR-0037 synthetic enrollment contract. No transport, real devices or credentials.
import assert from 'node:assert/strict';
import { createHash, createPublicKey, generateKeyPairSync, randomBytes, sign, verify } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';

const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const nonce = () => randomBytes(32).toString('hex');
const publicBytes = key => key.export({ format: 'der', type: 'spki' });
const proofBytes = (invite, key) => Buffer.from(JSON.stringify([
  'DUTIVA-SENTINEL-ENROLLMENT-FIXTURE-V1', invite.id, invite.tenant,
  invite.asset, invite.challenge, hash(key),
]), 'utf8');

function fixture(t) {
  const db = new DatabaseSync(':memory:');
  t.after(() => db.close());
  db.exec(`CREATE TABLE admins(tenant TEXT, actor TEXT, active INTEGER,
    PRIMARY KEY(tenant,actor));
    CREATE TABLE invitations(id TEXT PRIMARY KEY, tenant TEXT, asset TEXT,
    actor TEXT, token_hash TEXT, challenge TEXT, expires INTEGER, state TEXT);
    CREATE TABLE devices(id TEXT PRIMARY KEY, tenant TEXT, asset TEXT,
    key_hash TEXT, state TEXT);
    CREATE UNIQUE INDEX active_asset ON devices(tenant,asset) WHERE state='active';
    CREATE UNIQUE INDEX active_key ON devices(key_hash) WHERE state='active';
    INSERT INTO admins VALUES('tenant-a','admin-a',1),('tenant-b','admin-b',1);`);
  return db;
}

function activeAdmin(db, tenant, actor) {
  return !!db.prepare('SELECT 1 FROM admins WHERE tenant=? AND actor=? AND active=1').get(tenant, actor);
}

function atomic(db, work) {
  db.exec('BEGIN IMMEDIATE');
  try { const result = work(); db.exec('COMMIT'); return result; }
  catch (error) { db.exec('ROLLBACK'); throw error; }
}

function issue(db, tenant='tenant-a', asset='asset-a', actor='admin-a') {
  return atomic(db, () => {
    if (!activeAdmin(db, tenant, actor)) return null;
    if (db.prepare("SELECT 1 FROM devices WHERE tenant=? AND asset=? AND state='active'").get(tenant, asset)) return null;
    const invite = { id: nonce(), tenant, asset, token: nonce(), challenge: nonce() };
    db.prepare('INSERT INTO invitations VALUES(?,?,?,?,?,?,?,?)').run(
      invite.id, tenant, asset, actor, hash(invite.token), invite.challenge, 200, 'pending');
    return invite;
  });
}

function redeem(db, request, now=100) {
  return atomic(db, () => {
    const row = db.prepare('SELECT * FROM invitations WHERE id=?').get(request.id);
    if (!row || row.state !== 'pending' || now >= row.expires ||
        row.tenant !== request.tenant || row.asset !== request.asset ||
        hash(request.token) !== row.token_hash || !activeAdmin(db, row.tenant, row.actor)) return null;
    try {
      const key = createPublicKey({key: request.key, format:'der', type:'spki'});
      if (key.asymmetricKeyType !== 'ed25519' || !publicBytes(key).equals(request.key) ||
          !verify(null, proofBytes(row, request.key), key, request.proof)) return null;
    } catch { return null; }
    const keyHash = hash(request.key);
    const conflict = db.prepare("SELECT 1 FROM devices WHERE state='active' AND ((tenant=? AND asset=?) OR key_hash=?)").get(row.tenant,row.asset,keyHash);
    if (conflict) return null;
    const device = nonce();
    db.prepare('INSERT INTO devices VALUES(?,?,?,?,?)').run(device,row.tenant,row.asset,keyHash,'active');
    db.prepare("UPDATE invitations SET state='consumed' WHERE id=?").run(row.id);
    db.prepare("UPDATE invitations SET state='withdrawn' WHERE tenant=? AND asset=? AND state='pending'").run(row.tenant,row.asset);
    return device;
  });
}

function deviceRequest(invite, pair=generateKeyPairSync('ed25519')) {
  const key = publicBytes(pair.publicKey);
  return {...invite, key, proof: sign(null, proofBytes(invite,key),pair.privateKey)};
}

function offboard(db, tenant, asset, actor) {
  return atomic(db, () => {
    if (!activeAdmin(db,tenant,actor)) return false;
    db.prepare("UPDATE devices SET state='revoked' WHERE tenant=? AND asset=? AND state='active'").run(tenant,asset);
    db.prepare("UPDATE invitations SET state='withdrawn' WHERE tenant=? AND asset=? AND state='pending'").run(tenant,asset);
    return true;
  });
}

test('one-use invitation, proof and hashed token storage', t => {
  const db = fixture(t), invite = issue(db), request = deviceRequest(invite);
  assert.equal(db.prepare('SELECT token_hash FROM invitations').get().token_hash,hash(invite.token));
  assert.ok(redeem(db,request));
  assert.equal(redeem(db,request),null);
  assert.equal(db.prepare('SELECT count(*) AS n FROM devices').get().n,1);
});

test('tampered scope, token, challenge proof or key is rejected', t => {
  const db = fixture(t), invite = issue(db), request = deviceRequest(invite);
  for (const change of [{tenant:'tenant-b'},{asset:'asset-b'},{token:nonce()},
    {proof:Buffer.alloc(64)},{key:deviceRequest(invite).key}]) {
    assert.equal(redeem(db,{...request,...change}),null);
  }
  assert.ok(redeem(db,request));
});

test('expiry and current issuer role are checked on redemption', t => {
  const db = fixture(t), request = deviceRequest(issue(db));
  assert.equal(redeem(db,request,200),null);
  db.exec("UPDATE admins SET active=0 WHERE tenant='tenant-a'");
  assert.equal(redeem(db,request),null);
  assert.equal(issue(db),null);
  assert.equal(issue(db,'tenant-a','asset-a','admin-b'),null);
});

test('successful enrollment withdraws competing invitations', t => {
  const db = fixture(t), first = deviceRequest(issue(db)), second = deviceRequest(issue(db));
  assert.ok(redeem(db,first));
  assert.equal(redeem(db,second),null);
  assert.equal(issue(db),null);
});

test('active key cannot enroll a different asset or tenant', t => {
  const db = fixture(t), pair = generateKeyPairSync('ed25519');
  assert.ok(redeem(db,deviceRequest(issue(db),pair)));
  assert.equal(redeem(db,deviceRequest(issue(db,'tenant-a','asset-b'),pair)),null);
  assert.equal(redeem(db,deviceRequest(issue(db,'tenant-b','asset-b','admin-b'),pair)),null);
});

test('offboarding requires scoped admin and replacement gets a new identity', t => {
  const db = fixture(t), oldRequest = deviceRequest(issue(db));
  const old = redeem(db,oldRequest);
  assert.equal(offboard(db,'tenant-a','asset-a','admin-b'),false);
  assert.equal(offboard(db,'tenant-a','asset-a','admin-a'),true);
  const replacement = redeem(db,deviceRequest(issue(db)));
  assert.ok(replacement); assert.notEqual(replacement,old);
  assert.equal(db.prepare('SELECT state FROM devices WHERE id=?').get(old).state,'revoked');
  assert.equal(redeem(db,oldRequest),null);
});

test('offboarding withdraws unredeemed invitations', t => {
  const db = fixture(t), request = deviceRequest(issue(db));
  assert.equal(offboard(db,'tenant-a','asset-a','admin-a'),true);
  assert.equal(redeem(db,request),null);
});

// Shared only by the isolated integration fixture.
export { fixture, issue, redeem, deviceRequest, offboard, atomic, hash, publicBytes };
