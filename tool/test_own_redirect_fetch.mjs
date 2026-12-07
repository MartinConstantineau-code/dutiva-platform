// Synthetic loopback-only test of Node Fetch redirect:error. This is not
// a browser/Wasm integration test and uses no real credentials or data.
import http from 'node:http';
import assert from 'node:assert/strict';
let hits=0;
const listen=async s=>{
  await new Promise(r=>s.listen(0,'127.0.0.1',r));
  return `http://127.0.0.1:${s.address().port}`;
};
const target=http.createServer((req,res)=>{hits++;res.end('ok')});
const t=await listen(target);
const source=http.createServer((req,res)=>{
  req.resume();
  res.writeHead(Number(req.url.slice(1)),{Location:t});res.end();
});
const s=await listen(source);
try {
  for (const status of [301,302,303,307,308]) {
    await assert.rejects(fetch(s+'/'+status,{
      method:'POST',body:'synthetic-only',
      headers:{Authorization:'Bearer fixture-only'},redirect:'error'
    }));
  }
  assert.equal(hits,0);
  console.log('PASS: Node Fetch refused five redirect statuses; zero target contacts. Not a browser-worker test.');
} finally {source.close();target.close()}
