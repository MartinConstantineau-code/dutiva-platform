// June in the browser, the page's half (ADR-0004's web parity): the app's
// handle on her worker (june/worker.js), and the budget gate on the
// page's own thread. The speaker asks `fits` before every line and must
// hear at once, while the worker may be speaking: the page keeps a gate of
// its own (the engine's code, its tokenizer and the numbers the worker's
// engine reported), so the answer never waits on a sentence.
//
// window.dutivaJune: state(), fetch(), remove() (each a Promise of her
// files' state), load() (a Promise of {speed} once she's loaded and
// warmed, or null), speak(sentence, lang, index, safety) (a Promise of a
// part), stop(), fits(sentence), dispose(), and onUpdate(fn).
(() => {
  'use strict';

  let worker = null;
  let gate = null;
  let next = 0;
  const waiting = new Map();
  const listeners = new Set();
  const unavailable = { state: 'unavailable', total: 0, done: 0 };
  const supported = typeof Worker !== 'undefined' && typeof WebAssembly !== 'undefined';

  function voice() {
    if (!worker) {
      worker = new Worker('june/worker.js', { type: 'module', name: 'june' });
      worker.onmessage = (event) => {
        const m = event.data || {};
        if (m.type === 'update') {
          for (const f of listeners) f(m.state);
          return;
        }
        const done = waiting.get(m.id);
        waiting.delete(m.id);
        if (done) done(m);
      };
      worker.onerror = () => {
        for (const done of waiting.values()) done({ error: 'model' });
        waiting.clear();
        worker = null;
        gate = null;
      };
    }
    return worker;
  }

  function ask(type, extra) {
    return new Promise((resolve) => {
      const id = ++next;
      waiting.set(id, resolve);
      voice().postMessage({ ...extra, type, id });
    });
  }

  const result = async (type, extra) => {
    if (!supported) return unavailable;
    const m = await ask(type, extra);
    return m.error ? unavailable : m.result;
  };

  /** The page's gate: the engine's code on this thread, with her tokenizer. */
  async function makeGate(numbers) {
    const relaxed = WebAssembly.validate(
      new Uint8Array([
        0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 15, 1, 13, 0, 65, 1,
        253, 15, 65, 2, 253, 15, 253, 128, 2, 11,
      ]),
    );
    const june = await import(new URL('june/vendor/june.js', document.baseURI).href);
    await june.default({
      module_or_path: new URL(
        relaxed ? 'june/vendor/june_bg.wasm' : 'june/vendor/june_simd_bg.wasm',
        document.baseURI,
      ),
    });
    const cache = await caches.open('june-voice');
    const tok = await cache.match(new URL('june/files/tokenizer.json', document.baseURI).href);
    if (!tok) return null;
    return new june.Gate(
      new Uint8Array(await tok.arrayBuffer()),
      numbers.promptLen,
      numbers.seqBudget,
      numbers.frameRate,
    );
  }

  window.dutivaJune = {
    state: () => result('state'),
    fetch: () => result('fetch'),
    remove: async () => {
      const s = await result('remove');
      gate = null;
      return s;
    },
    load: async () => {
      if (!supported) return null;
      const m = await ask('load');
      if (m.error) return null;
      try {
        gate = await makeGate(m.result);
      } catch (e) {
        gate = null;
      }
      return gate ? { speed: m.result.speed } : null;
    },
    speak: async (sentence, lang, index, safety) => {
      const m = await ask('speak', { sentence, lang, index, safety });
      if (m.error) throw new Error(m.error);
      return m.result;
    },
    stop: () => {
      if (worker) worker.postMessage({ type: 'stop' });
    },
    fits: (sentence) => !!gate && gate.fits(sentence),
    dispose: () => {
      if (worker) worker.terminate();
      worker = null;
      gate = null;
      for (const done of waiting.values()) done({ error: 'cancelled' });
      waiting.clear();
    },
    onUpdate: (f) => listeners.add(f),
  };
})();
