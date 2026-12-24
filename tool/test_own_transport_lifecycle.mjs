// Network lifecycle regression for the exact browser worker, using Node's
// worker_threads and Fetch adapter. No browser/CORS/cookie claim is made.
// All requests use disposable loopback endpoints and synthetic content.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {Worker, BroadcastChannel} from 'node:worker_threads';
import {setTimeout as sleep} from 'node:timers/promises';
import {test} from 'node:test';

const source = readFileSync(process.env.DUTIVA_TRANSPORT_WORKER || new URL('../core/dutiva-core/src/own_transport_worker.js', import.meta.url), 'utf8');
const adapter = `const {parentPort, BroadcastChannel} = require('node:worker_threads');
  globalThis.self = globalThis;
  globalThis.BroadcastChannel = BroadcastChannel;
  globalThis.postMessage = value => parentPort.postMessage(value);
  parentPort.on('message', data => self.onmessage({data}));\n`;
const waitFor = async (condition, label, timeout = 6000) => {
  const end = Date.now() + timeout;
  while (!condition()) {
    assert.ok(Date.now() < end, `timeout: ${label}`);
    await sleep(10);
  }
};

test('own transport network lifecycle (Node adapter, not browser)', async t => {
  const events = new Map();
  const record = (path, event) => {
    if (!events.has(path)) events.set(path, new Set());
    events.get(path).add(event);
  };
  const has = (path, event) => events.get(path)?.has(event) ?? false;
  const server = createServer((req, res) => {
    const path = req.url;
    record(path, 'request');
    if (req.headers.authorization !== 'Bearer synthetic-only') record(path, 'bad-key');
    req.resume();
    if (path === '/ok') return res.end('ok');
    if (path === '/error') { res.statusCode = 422; return res.end('error'); }
    if (path === '/redirect') {res.writeHead(307, {location: '/never'}); return res.end();}
    if (path === '/never') return res.end('unexpected');
    if (path === '/headers') res.setHeader('x-fixture', 'x'.repeat(1024));
    let chunks = 0;
    const send = () => {
      if (res.destroyed) return;
      if (chunks === 100) {record(path, 'completed'); res.end(); return;}
      chunks++;
      res.write(Buffer.alloc(16384, 120));
      timer = setTimeout(send, 10);
    };
    let timer;
    res.on('close', () => {
      clearTimeout(timer);
      if (!res.writableFinished) record(path, 'aborted');
    });
    send();
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const base = `http://127.0.0.1:${server.address().port}`;
  const worker = new Worker(adapter + source, {eval: true});
  const channel = new BroadcastChannel('dutiva-own-transport-cancel');
  try {
    assert.equal((await once(worker, 'message'))[0], 'ready');
    let next = 1;
    const start = (path, extra = {}) => {
      const headerLimit = extra.headerLimit ?? 32768;
      const limit = extra.limit ?? 4 * 1024 * 1024;
      const control = new Int32Array(new SharedArrayBuffer(48));
      const out = new Uint8Array(new SharedArrayBuffer(extra.bufferSize ?? headerLimit + limit));
      const id = extra.requestId ?? next++;
      worker.postMessage({control: control.buffer, out: out.buffer, outSize: out.length,
        headerLimit, limit, requestLimit: 4096, timeout: 5000, requestId: id,
        url: base + path, method: 'POST', headers: {authorization: 'Bearer synthetic-only', 'content-type':'text/plain'},
        body: new TextEncoder().encode('synthetic'), kind: 'request', ...extra});
      return {control, out, id, headerLimit};
    };
    const state = r => Atomics.load(r.control, 0);
    const bytes = r => Atomics.load(r.control, 2);
    const result = async r => {
      await waitFor(() => state(r) === 3, `request ${r.id}`);
      return {status: Atomics.load(r.control, 1), failed: Atomics.load(r.control, 4),
        reason: Atomics.load(r.control, 5), id: Atomics.load(r.control, 6) >>> 0,
        body: new TextDecoder().decode(r.out.slice(r.headerLimit, r.headerLimit + Math.min(bytes(r), 16)))};
    };
    await t.test('direct response and exact identity', async () => {
      const r = start('/ok');
      assert.deepEqual(await result(r), {status:200,failed:0,reason:0,id:r.id,body:'ok'});
    });
    await t.test('ordinary HTTP error remains a response', async () => {
      const r = await result(start('/error'));
      assert.equal(r.status, 422); assert.equal(r.failed, 0); assert.equal(r.body, 'error');
    });
    await t.test('redirect and oversized request never reach forbidden target', async () => {
      assert.equal((await result(start('/redirect'))).failed, 1);
      assert.equal((await result(start('/oversized-request', {requestLimit:1}))).reason, 1);
      assert.ok(!events.has('/never')); assert.ok(!events.has('/oversized-request'));
    });
    await t.test('oversized header refusal terminates actual network response', async () => {
      const r = await result(start('/headers', {headerLimit:128}));
      assert.equal(r.failed, 1); assert.equal(r.reason, 4);
      await waitFor(() => has('/headers','aborted') || has('/headers','completed'), 'header network termination');
      assert.ok(has('/headers','aborted'), 'header rejection left response downloading until completion');
      assert.ok(!has('/headers','completed'));
    });
    await t.test('body limit aborts network response', async () => {
      const r = await result(start('/body-limit', {limit:1024}));
      assert.equal(r.reason, 3);
      await waitFor(() => has('/body-limit','aborted'), 'body abort');
    });
    await t.test('stream progress, exact request cancellation, exact-token cancellation, unrelated same-kind completion', async () => {
      const first = start('/exact-cancel', {kind:'chat', cancelToken:'token-first'});
      const unaffected = start('/unaffected', {kind:'chat', cancelToken:'token-unaffected'});
      await waitFor(() => bytes(first) > 0 && bytes(unaffected) > 0, 'stream progress');
      assert.equal(state(first), 2); assert.equal(state(unaffected), 2);
      worker.postMessage({cancel:first.id});
      assert.equal((await result(first)).failed, 1);
      const third = start('/broadcast-chat', {kind:'chat', cancelToken:'token-third'});
      await waitFor(() => bytes(third) > 0, 'broadcast stream progress');
      channel.postMessage('chat');
      channel.postMessage('cancel:token-third');
      assert.equal((await result(third)).failed, 1);
      assert.equal((await result(unaffected)).failed, 0);
      assert.equal(bytes(unaffected), 100*16384);
      await waitFor(() => has('/exact-cancel','aborted') && has('/broadcast-chat','aborted'), 'both network aborts');
      assert.ok(has('/unaffected','completed'));
    });
    await t.test('malformed buffer budgets and request limits are refused before network I/O', async () => {
      const invalid = [
        {headerLimit: 0}, {headerLimit: -1, bufferSize: 4194304},
        {headerLimit: 32769}, {headerLimit: 128.5, bufferSize: 4194433},
        {limit: 16777217, bufferSize: 65536}, {limit: 0},
        {outSize: 1}, {bufferSize: 4194304}, {out: new ArrayBuffer(4194304)},
        {requestLimit: 0}, {requestLimit: 64*1024*1024+1}, {requestLimit: NaN},
        {body: 'not-a-byte-array'}, {cancelToken: 'bad token'}, {cancelToken: ''},
        {cancelToken: 42},
      ];
      for (const [index, extra] of invalid.entries()) {
        const path = '/invalid-' + index;
        const r = await result(start(path, extra));
        assert.equal(r.reason, 1, path);
        assert.ok(!events.has(path), path + ' reached network');
      }
    });
    await t.test('a token cancelled before its request starts never reaches the network', async () => {
      channel.postMessage('cancel:token-early');
      await sleep(20);
      const early = start('/early-cancelled', {kind:'chat', cancelToken:'token-early'});
      assert.equal((await result(early)).reason, 1);
      assert.ok(!events.has('/early-cancelled'));
    });
    await t.test('duplicate active identity cannot replace cancellation ownership', async () => {
      const first = start('/duplicate-original', {kind:'chat', cancelToken:'token-duplicate'});
      await waitFor(() => bytes(first) > 0, 'original stream');
      const duplicate = start('/duplicate-forbidden', {requestId:first.id, kind:'speech'});
      assert.equal((await result(duplicate)).reason, 1);
      assert.ok(!events.has('/duplicate-forbidden'));
      const duplicateToken = start('/duplicate-token-forbidden', {kind:'chat', cancelToken:'token-duplicate'});
      assert.equal((await result(duplicateToken)).reason, 1);
      assert.ok(!events.has('/duplicate-token-forbidden'));
      channel.postMessage('cancel:token-duplicate');
      assert.equal((await result(first)).failed, 1);
      await waitFor(() => has('/duplicate-original','aborted'), 'original abort');
    });
    await t.test('malformed control message does not crash worker', async () => {
      worker.postMessage(null);
      worker.postMessage({control: new SharedArrayBuffer(4)});
      worker.postMessage({control: new ArrayBuffer(48)});
      assert.equal((await result(start('/ok'))).body, 'ok');
    });
    await t.test('worker reusable and only synthetic authorization dispatched', async () => {
      assert.equal((await result(start('/ok'))).body, 'ok');
      assert.ok([...events.values()].every(e => !e.has('bad-key')));
    });
  } finally {
    channel.close();
    await worker.terminate();
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
  }
});
