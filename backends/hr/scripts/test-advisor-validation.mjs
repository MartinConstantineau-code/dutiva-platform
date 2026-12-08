// Synthetic tests of server helpers; not a database authorization test.
import test from 'node:test';
import assert from 'node:assert/strict';
import { ceilingAllows, advisorAuthority, proposalDigest } from '../supabase/functions/_shared/agentAuthorization.ts';
import { validAgentActionPayload } from '../supabase/functions/_shared/agentActionPayload.ts';

for (const kind of ['read','organize','remind','draft','record','send','money','verdict']) {
  for (const level of ['off','suggest','prepare','act']) {
    for (const stage of ['proposal','approved_execution']) {
      test(`${kind}/${level}/${stage}`, () => assert.equal(ceilingAllows({[kind]:level},kind,stage), ['prepare','act'].includes(level)));
    }
  }
}
for (const bad of [null,[],false,'act',17,{record:'invalid'},{record:null},{record:undefined}]) {
  test(`reject malformed ceiling ${JSON.stringify(bad)}`, () => assert.equal(ceilingAllows(bad,'record','proposal'),false));
}
test('omitted kind retains documented default', () => assert.equal(ceilingAllows({send:'off'},'record','proposal'),true));
const valid = {role:'member',status:'active',access_expires_at:null,granted_modules:[]};
function authority(member=valid, ceiling={}) {
  const db = {from(table) {const q = {select(){return q},eq(){return q},async maybeSingle(){return {data:table==='organization_members'?member:{agent_ceiling:ceiling},error:null}}};return q},async rpc(){return {data:true,error:null}}};
  return advisorAuthority(db,'synthetic-org','synthetic-user','compliance');
}
for (const expiry of ['', 'invalid',123,undefined,'2000-01-01T00:00:00Z']) {
  test(`reject expiry ${JSON.stringify(expiry)}`, async () => assert.equal(await authority({...valid,access_expires_at:expiry}),null));
}
for (const ceiling of [null,[],false,'act',123]) {
  test(`reject malformed server ceiling ${JSON.stringify(ceiling)}`, async () => assert.equal(await authority(valid,ceiling),null));
}
test('nullable expiry and future expiry accepted', async () => {
  assert.ok(await authority());
  assert.ok(await authority({...valid,access_expires_at:'2099-01-01T00:00:00Z'}));
});
test('digest canonical ordering and actor/tenant binding', async () => {
  const p={orgId:'org',requestedByUserId:'user',toolId:'tasks.create',actionKind:'record',payload:{a:1,b:2}};
  const d=await proposalDigest(p);
  assert.equal(d,await proposalDigest({...p,payload:{b:2,a:1}}));
  assert.notEqual(d,await proposalDigest({...p,orgId:'other'}));
  assert.notEqual(d,await proposalDigest({...p,requestedByUserId:'other'}));
});
for (const date of ['2026-02-29','2026-13-01','2026-04-31','2026-00-01','2026-01-00','0000-01-01','1900-02-29','2024-02-29','2000-02-29','2026-12-08',null,undefined]) {
  for (const [tool,key] of [['tasks.create','dueDate'],['communications.log','scheduledFor']]) {
    test(`${tool} date ${date}`,()=>assert.equal(validAgentActionPayload(tool,{title:'Synthetic',[key]:date}),['2024-02-29','2000-02-29','2026-12-08',null,undefined].includes(date)));
  }
}
for (const address of ['a@example.test@other.test','a@.','a@foo..test','a@-foo.test','a..b@example.test','a,b@example.test','a\u0000@example.test','a@example.test','a.b+tag@sub.example.test',"o'neil@example.test",'a@xn--caf-dma.test']) {
  test(`mailbox ${JSON.stringify(address)}`,()=>assert.equal(validAgentActionPayload('documents.send_for_signature',{title:'Synthetic',targetId:'00000000-0000-0000-0000-000000000001',email:address}),['a@example.test','a.b+tag@sub.example.test',"o'neil@example.test",'a@xn--caf-dma.test'].includes(address)));
}
