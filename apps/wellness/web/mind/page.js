// Mira's mind in the browser, the page's half (ADR-0016's web parity):
// the app's handle on the model's worker (mind/worker.js), and the relay
// for the core's calls. The core asks the member's own model at
// http://127.0.0.1:47321, as on a phone; in a browser nothing listens
// there: the service worker (sw.js, `mind`) answers instead, by asking
// this page, which asks the model's worker. Nothing leaves the device.
//
// window.dutivaMind: state(), download(), remove() (each a Promise of
// the model's state), controlled() (whether the service worker answers
// for it yet), and onUpdate(fn) (the download as it moves).
(() => {
  'use strict';

  let worker = null;
  let next = 0;
  const waiting = new Map();
  const listeners = new Set();

  function model() {
    if (!worker) {
      worker = new Worker('mind/worker.js', { name: 'mira-mind' });
      worker.onmessage = (event) => {
        const m = event.data || {};
        if (m.type === 'update') {
          for (const f of listeners) f(m.state);
          return;
        }
        const done = waiting.get(m.id);
        waiting.delete(m.id);
        if (done) done(m.result);
      };
      worker.onerror = () => {
        // A worker that can't start answers nothing: every call waiting
        // hears that, and the next call starts a fresh one.
        for (const done of waiting.values()) done(null);
        waiting.clear();
        worker = null;
      };
    }
    return worker;
  }

  function ask(type, extra) {
    return new Promise((resolve) => {
      const id = ++next;
      waiting.set(id, resolve);
      model().postMessage({ ...extra, type, id });
    });
  }

  const unsupported = { state: 'unsupported', why: 'webgpu', done: 0, total: 0 };
  const supported = typeof Worker !== 'undefined' && 'storage' in navigator && 'gpu' in navigator;

  window.dutivaMind = {
    state: () => (supported ? ask('state') : Promise.resolve(unsupported)),
    download: () => (supported ? ask('download') : Promise.resolve(unsupported)),
    remove: () => (supported ? ask('remove') : Promise.resolve(unsupported)),
    controlled: () => !!(navigator.serviceWorker && navigator.serviceWorker.controller),
    onUpdate: (f) => listeners.add(f),
  };

  // The service worker relays the core's model calls here. The first
  // message says this page took the call; the second is the answer.
  if (navigator.serviceWorker) {
    navigator.serviceWorker.addEventListener('message', (event) => {
      const m = event.data || {};
      const port = event.ports && event.ports[0];
      if (m.type !== 'mind-ask' || !port) return;
      port.postMessage({ type: 'here' });
      (async () => {
        if (!supported) return { status: 404, body: '{"error":"model_missing"}' };
        if (m.method === 'GET' && m.path === '/v1/models') {
          const s = await ask('state');
          return s && s.state === 'ready'
            ? { status: 200, body: JSON.stringify({ object: 'list', data: [{ id: s.model, object: 'model' }] }) }
            : { status: 404, body: '{"error":"model_missing"}' };
        }
        if (m.method === 'POST' && m.path === '/v1/chat/completions') {
          return (await ask('chat', { body: m.body })) || { status: 503, body: '{"error":"cant_start"}' };
        }
        return { status: 404, body: '{"error":"not_found"}' };
      })().then(
        (answer) => port.postMessage({ type: 'answer', ...answer }),
        () => port.postMessage({ type: 'answer', status: 500, body: '{"error":"model"}' }),
      );
    });
  }
})();
