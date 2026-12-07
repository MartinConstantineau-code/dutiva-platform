import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {authorizeGeneratedSpeech} from './voice-authorization.mjs';
const server = {ownerId:'member-a',configRevision:'config-1',voice:'fixture',route:'parts',enabled:true};
const request = {permitId:'00000000-0000-4000-8000-000000001901',lang:'fr',voice:'fixture',text:'Bonjour.'};
const digest = text => createHash('sha256').update(text).digest('hex');
const fixture = () => {
  const permit = {ownerId:server.ownerId, permitId:request.permitId, route:server.route,
    voice:server.voice,configRevision:server.configRevision,lang:request.lang,textDigest:digest(request.text)};
  let used=false, calls=0, eligible=true;
  return { revoke:()=>{eligible=false}, calls:()=>calls, consume: async tuple => {
    calls++;
    if (used || !eligible || Object.keys(permit).some(k=>permit[k]!==tuple[k])) return false;
    used=true; return true;
  }};
};
test('server-owned tuple exactly binds permitted speech and excludes content',async()=>{
  let received;
  assert.equal(await authorizeGeneratedSpeech(request,server,async p=>{received=p;return true}),true);
  assert.equal(received.textDigest,digest(request.text));assert.equal(received.ownerId,'member-a');
  assert.equal('text' in received,false);assert.equal('safety' in received,false);
});
test('one permit can be consumed only once under fake atomic consumer',async()=>{
  const f=fixture();assert.equal(await authorizeGeneratedSpeech(request,server,f.consume),true);
  assert.equal(await authorizeGeneratedSpeech(request,server,f.consume),false);
});
test('changed text, whitespace or language fails exact matching',async()=>{
  for(const changes of [{text:'Bonjour! '},{text:'Bonjour. '},{lang:'en'}]) {
    const f=fixture();assert.equal(await authorizeGeneratedSpeech({...request,...changes},server,f.consume),false);
  }
});
test('different member, route or config revision cannot use permit',async()=>{
  for(const changes of [{ownerId:'member-b'},{route:'legacy'},{configRevision:'config-2'}]) {
    const f=fixture();assert.equal(await authorizeGeneratedSpeech(request,{...server,...changes},f.consume),false);
  }
});
test('wrong voice, missing permit, disabled provider and invalid language fail before consume',async()=>{
  const f=fixture();for(const changes of [{voice:'other'},{permitId:''},{lang:'xx'}]) assert.equal(await authorizeGeneratedSpeech({...request,...changes},server,f.consume),false);
  assert.equal(await authorizeGeneratedSpeech(request,{...server,enabled:false},f.consume),false);assert.equal(f.calls(),0);
});
test('empty and oversized text fail closed without truncation',async()=>{
  const f=fixture();for(const text of ['','   ','😀'.repeat(2001)]) assert.equal(await authorizeGeneratedSpeech({...request,text},server,f.consume),false);assert.equal(f.calls(),0);
});
test('revocation or trusted safety denial wins over client claims',async()=>{
  const f=fixture();f.revoke();assert.equal(await authorizeGeneratedSpeech({...request,safety:false},server,f.consume),false);
});
test('unavailable consumer and non-boolean result fail closed',async()=>{
  assert.equal(await authorizeGeneratedSpeech(request,server,async()=>{throw Error('unavailable')}),false);
  assert.equal(await authorizeGeneratedSpeech(request,server,async()=>({ok:true})),false);
});
