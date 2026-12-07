// Executable reference model of the PROPOSED consent contract, not production code.
import assert from 'node:assert/strict';
import {test} from 'node:test';

class Vault {
  constructor() { this.accounts = new Map(); }
  account(owner) {
    if (!this.accounts.has(owner)) this.accounts.set(owner, {epoch:0, rows:new Map(), receipts:new Map()});
    return this.accounts.get(owner);
  }
  seed(owner, id, confirmed=false) {
    this.account(owner).rows.set(id, {confirmed, consent:false, revision:0, deleted:false});
  }
  apply(owner, op) {
    const a=this.account(owner);
    // Deterministic fixture fingerprint; production needs canonical validated fields.
    const fingerprint=JSON.stringify([op.kind,op.id??null,op.epoch??null,op.revision??null,op.allow??null]);
    const prior=a.receipts.get(op.key);
    if(prior) return prior.fingerprint===fingerprint ? prior.result : 'key_conflict';
    const record=result=>{a.receipts.set(op.key,{fingerprint,result});return result;};
    if(op.kind==='revoke_all') {
      a.epoch++;
      for(const row of a.rows.values()) if(!row.deleted){row.consent=false;row.revision++;}
      return record('ok');
    }
    const row=a.rows.get(op.id);
    if(!row||row.deleted) return record('not_found');
    if(op.kind==='delete'){row.deleted=true;row.consent=false;row.revision++;return record('ok');}
    if(op.kind==='withdraw'){row.consent=false;row.revision++;return record('ok');}
    if(op.kind==='confirm'&&row.confirmed)return record('already_confirmed');
    if(op.epoch!==a.epoch||op.revision!==row.revision)return record('stale');
    if(op.kind==='confirm'&&typeof op.allow==='boolean'){
      row.confirmed=true;row.consent=op.allow;row.revision++;return record('ok');
    }
    if(op.kind==='grant'&&row.confirmed){row.consent=true;row.revision++;return record('ok');}
    return record('denied');
  }
  mayRead(owner,id){const row=this.account(owner).rows.get(id);return !!(row?.confirmed&&row.consent&&!row.deleted);}
}
const setup=(confirmed=true)=>{const v=new Vault();v.seed('a','m',confirmed);return v;};
const op=(kind,key,fields={})=>({kind,key,id:'m',epoch:0,revision:0,...fields});
test('confirm, revoke, replay never restores access',()=>{
  const v=setup(false), c=op('confirm','c',{allow:true});
  assert.equal(v.apply('a',c),'ok');assert.equal(v.apply('a',op('withdraw','w')),'ok');
  assert.equal(v.apply('a',c),'ok');assert.equal(v.mayRead('a','m'),false);
  assert.equal(v.apply('a',op('confirm','another',{allow:true,revision:2})),'already_confirmed');
});
test('grant, withdraw, replay and distinct stale grant',()=>{
  const v=setup(),g=op('grant','g');assert.equal(v.apply('a',g),'ok');
  v.apply('a',op('withdraw','w'));assert.equal(v.apply('a',g),'ok');
  assert.equal(v.apply('a',op('grant','stale')),'stale');assert.equal(v.mayRead('a','m'),false);
});
test('account epoch invalidates other-device grant and first confirmation',()=>{
  const v=setup();v.seed('a','draft');v.apply('a',op('revoke_all','all'));
  assert.equal(v.apply('a',op('grant','offline')),'stale');
  assert.equal(v.apply('a',op('confirm','c',{id:'draft',allow:true})),'stale');
  assert.equal(v.mayRead('a','draft'),false);
});
test('explicit fresh grant after withdrawal works',()=>{
  const v=setup();v.apply('a',op('withdraw','w'));
  assert.equal(v.apply('a',op('grant','fresh',{revision:1})),'ok');assert.equal(v.mayRead('a','m'),true);
});
test('same operation key with changed payload is refused',()=>{
  const v=setup();v.apply('a',op('withdraw','same'));
  assert.equal(v.apply('a',op('grant','same',{revision:1})),'key_conflict');assert.equal(v.mayRead('a','m'),false);
});
test('repeated withdrawal does not revoke a later explicit grant',()=>{
  const v=setup(),w=op('withdraw','w');v.apply('a',w);v.apply('a',op('grant','g',{revision:1}));
  v.apply('a',w);assert.equal(v.mayRead('a','m'),true);
});
test('two competing grants: one revision wins',()=>{
  const v=setup();assert.equal(v.apply('a',op('grant','g1')),'ok');assert.equal(v.apply('a',op('grant','g2')),'stale');
});
test('closed pattern confirmation never grants access',()=>{
  const v=setup(false);assert.equal(v.apply('a',op('confirm','c',{allow:false})),'ok');assert.equal(v.mayRead('a','m'),false);
});
test('other account cannot grant or revoke a row',()=>{
  const v=setup();assert.equal(v.apply('b',op('grant','g')),'not_found');assert.equal(v.apply('b',op('withdraw','w')),'not_found');assert.equal(v.mayRead('a','m'),false);
});
test('delete stays final',()=>{
  const v=setup();v.apply('a',op('delete','d'));assert.equal(v.apply('a',op('grant','g',{revision:1})),'not_found');assert.equal(v.mayRead('a','m'),false);
});
test('revoke all includes rows not present on initiating device',()=>{
  const v=setup();v.seed('a','other',true);v.apply('a',op('grant','g',{id:'other'}));v.apply('a',op('revoke_all','all'));assert.equal(v.mayRead('a','other'),false);
});
test('duplicate revoke all does not invalidate a new grant',()=>{
  const v=setup(),all=op('revoke_all','all');v.apply('a',all);v.apply('a',op('grant','g',{epoch:1,revision:1}));v.apply('a',all);assert.equal(v.mayRead('a','m'),true);
});
