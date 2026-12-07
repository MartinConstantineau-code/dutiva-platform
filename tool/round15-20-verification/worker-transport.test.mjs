// Node execution of the isolated round-7 worker, not a browser integration test.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {pathToFileURL} from 'node:url';
import {resolve} from 'node:path';
const workerFile = process.env.DUTIVA_WORKER_FILE || 'tool/round7-prototypes/own_fetch_worker.js';
const start = async handler => {
  const server = createServer(handler);
  server.listen(0,'127.0.0.1'); await once(server,'listening');
  return {server,url:`http://127.0.0.1:${server.address().port}`};
};
test('isolated worker Fetch transport, loopback fixtures only',async t=>{
  let targetHits=0, sourceHits=0, seen;
  const target=await start((req,res)=>{targetHits++;res.end('unexpected');});
  const source=await start((req,res)=>{
    sourceHits++;
    if(req.url.startsWith('/redirect/')) {
      const [, , code, dest]=req.url.split('/');
      res.writeHead(Number(code),{location:dest==='same'?'/unexpected':target.url+'/unexpected'});res.end();return;
    }
    if(req.url==='/unexpected'){targetHits++;res.end('unexpected');return;}
    if(req.url==='/large'){res.end('x'.repeat(2048));return;}
    if(req.url==='/slow'){setTimeout(()=>res.end('late'),150);return;}
    let body='';req.on('data',b=>body+=b);req.on('end',()=>{seen={authorization:req.headers.authorization,body,referer:req.headers.referer,cookie:req.headers.cookie};res.end('ok');});
  });
  t.after(()=>{source.server.closeAllConnections();target.server.closeAllConnections();source.server.close();target.server.close();delete globalThis.self;});
  globalThis.self={};
  await import(pathToFileURL(resolve(workerFile)).href);
  let seq=0;
  const call=async (url,opts={})=>{
    const id=++seq;let result;
    self.postMessage=value=>{result=value};
    await self.onmessage({data:{id,url,method:'POST',headers:{authorization:'Bearer synthetic','content-type':'text/plain'},body:'fixture',...opts}});
    assert.equal(result.id,id);return result;
  };
  await t.test('direct request and bounded response',async()=>{
    const r=await call(source.url+'/direct');assert.equal(r.ok,true);assert.equal(new TextDecoder().decode(r.body),'ok');
    assert.deepEqual(seen,{authorization:'Bearer synthetic',body:'fixture',referer:undefined,cookie:undefined});
  });
  for(const status of [301,302,303,307,308]) await t.test(`reject ${status} same and cross origin`,async()=>{
    for(const dest of ['same','cross']) assert.equal((await call(source.url+`/redirect/${status}/${dest}`)).ok,false);
    assert.equal(targetHits,0);
  });
  await t.test('response size bound',async()=>assert.equal((await call(source.url+'/large',{limit:100})).ok,false));
  await t.test('timeout bound',async()=>assert.equal((await call(source.url+'/slow',{timeout:20})).ok,false));
  await t.test('invalid size rejected before dispatch',async()=>{const n=sourceHits;assert.equal((await call(source.url+'/direct',{limit:0})).ok,false);assert.equal(sourceHits,n);});
});
