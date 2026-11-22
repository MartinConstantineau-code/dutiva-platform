// June in the browser (ADR-0004, the web's parity with the phone,
// ADR-0008): her engine (bindings/june-web: dutiva-speech's WebEngine,
// the phone's model and rules, built for WebAssembly) in this worker,
// one sentence at a time, stepped a few frames at a time so a stop is
// heard between steps.
//
// - Her files: Pocket TTS's weights straight from Kyutai on Hugging Face
//   (pinned revision, CC BY 4.0, 219 MB), and her own three small files
//   from the app (`files/`, tool/june_web.dart). Kept in the browser's
//   cache (`june-voice`), downloaded once on the member's say. The engine
//   checks each file's SHA-256 against her recipe before it loads.
// - Two builds of the engine: with Relaxed SIMD where the browser has it,
//   plain SIMD elsewhere (Safari). One thread.
// - Nothing spoken is kept: a sentence's audio goes to the page and is
//   gone from here.
//
// Messages in: {id, type: 'state' | 'fetch' | 'remove' | 'load'} |
//   {id, type: 'speak', sentence, lang, index, safety} | {type: 'stop'}.
// Messages out: {id, result} | {id, error: code} |
//   {type: 'update', state} (the download as it moves).

import init, { June } from './vendor/june.js';

const CACHE = 'june-voice';
const HF =
  'https://huggingface.co/kyutai/pocket-tts-without-voice-cloning/resolve/' +
  'a7056f505a4a8ca72d8b5fb1440071d6f1a35739/languages/english_2026-10/';
/** June's four files: where each comes from, and the big one's size. */
const FILES = {
  'config.json': { url: new URL('files/config.json', import.meta.url).href },
  'tokenizer.json': { url: new URL('files/tokenizer.json', import.meta.url).href },
  'june-pocket.safetensors': { url: new URL('files/june-pocket.safetensors', import.meta.url).href },
  'model.safetensors': { url: HF + 'model.safetensors', size: 219029196 },
};
const NAMES = Object.keys(FILES);
const TOTAL = 219029196 + 1089 + 245020 + 512120;

let downloading = null; // {done, abort}
let failed = false;
let june = null;
let epoch = 0;
let queue = Promise.resolve();

const post = (m, transfer) => self.postMessage(m, transfer || []);
const update = async () => post({ type: 'update', state: await state() });

async function kept() {
  const cache = await caches.open(CACHE);
  const have = await Promise.all(NAMES.map((n) => cache.match(FILES[n].url)));
  return have.every(Boolean);
}

/** A tiny module using a Relaxed SIMD instruction: valid where the browser has it. */
const RELAXED = new Uint8Array([
  0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 15, 1, 13, 0, 65, 1, 253, 15,
  65, 2, 253, 15, 253, 128, 2, 11,
]);
/** The same with plain SIMD (`i8x16.swizzle`): the floor the engine needs. */
const SIMD = new Uint8Array([
  0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 14, 1, 12, 0, 65, 1, 253, 15,
  65, 2, 253, 15, 253, 14, 11,
]);

async function state() {
  if (!WebAssembly.validate(SIMD) || typeof caches === 'undefined') {
    return { state: 'unavailable', total: 0, done: 0 };
  }
  if (downloading) return { state: 'downloading', total: TOTAL, done: downloading.done };
  if (await kept()) {
    return { state: 'ready', total: TOTAL, done: TOTAL, paths: Object.fromEntries(NAMES.map((n) => [n, n])) };
  }
  return { state: failed ? 'failed' : 'absent', total: TOTAL, done: 0 };
}

async function fetchAll() {
  if (downloading || (await kept())) return state();
  failed = false;
  try {
    await navigator.storage?.persist?.();
  } catch (e) {
    // The download goes ahead.
  }
  const abort = new AbortController();
  downloading = { done: 0, abort };
  (async () => {
    const cache = await caches.open(CACHE);
    try {
      let base = 0;
      for (const name of NAMES) {
        const { url } = FILES[name];
        if (await cache.match(url)) {
          base += name === 'model.safetensors' ? FILES[name].size : 0;
          continue;
        }
        const res = await fetch(url, {
          signal: abort.signal,
          credentials: url.startsWith(HF) ? 'omit' : 'same-origin',
          referrerPolicy: 'no-referrer',
          cache: 'no-store',
        });
        if (!res.ok) throw new Error(`http_${res.status}`);
        const reader = res.body.getReader();
        const parts = [];
        let got = 0;
        let told = 0;
        for (;;) {
          const { done, value } = await reader.read();
          if (done) break;
          parts.push(value);
          got += value.byteLength;
          downloading.done = base + got;
          if (Date.now() - told > 500) {
            told = Date.now();
            update();
          }
        }
        await cache.put(url, new Response(new Blob(parts)));
        base += got;
      }
    } catch (e) {
      if (!abort.signal.aborted) failed = true;
    } finally {
      downloading = null;
      update();
    }
  })();
  return state();
}

async function remove() {
  if (downloading) downloading.abort.abort();
  while (downloading) await new Promise((r) => setTimeout(r, 50));
  failed = false;
  if (june) {
    june.free();
    june = null;
  }
  await caches.delete(CACHE);
  return state();
}

async function bytes(cache, name) {
  const res = await cache.match(FILES[name].url);
  if (!res) throw new Error('missing_asset');
  return new Uint8Array(await res.arrayBuffer());
}

/** Loads her and runs the one warm-up of the run (the device check's speed). */
async function load() {
  if (!june) {
    const cache = await caches.open(CACHE);
    const relaxed = WebAssembly.validate(RELAXED);
    await init({
      module_or_path: new URL(relaxed ? 'vendor/june_bg.wasm' : 'vendor/june_simd_bg.wasm', import.meta.url),
    });
    june = June.load(
      'june-pocket@1',
      await bytes(cache, 'config.json'),
      await bytes(cache, 'model.safetensors'),
      await bytes(cache, 'tokenizer.json'),
      await bytes(cache, 'june-pocket.safetensors'),
    );
  }
  const warm = await say('Hello.', 'en', 0, false, epoch);
  const speed = warm.speed;
  warm.free();
  return {
    promptLen: june.promptLen(),
    seqBudget: june.seqBudget(),
    frameRate: june.frameRate(),
    speed,
  };
}

/** A turn of the event loop, to hear a stop. */
const breathe = () =>
  new Promise((resolve) => {
    const c = new MessageChannel();
    c.port1.onmessage = () => resolve();
    c.port2.postMessage(null);
  });

async function say(sentence, lang, index, safety, issued) {
  if (!june) throw new Error('missing_asset');
  if (issued !== epoch) throw new Error('cancelled');
  june.start(sentence, lang, index, safety, performance.now());
  while (june.step(2)) {
    await breathe();
    if (issued !== epoch) {
      june.stop();
      throw new Error('cancelled');
    }
  }
  return june.finish(performance.now());
}

function code(e) {
  const m = e && e.message ? e.message : String(e);
  return /^[a-z_0-9]+$/.test(m) ? m : 'model';
}

self.onmessage = (event) => {
  const m = event.data || {};
  if (m.type === 'stop') {
    // Ends the sentence under way and every one asked for before now.
    epoch += 1;
    return;
  }
  const issued = epoch;
  // One call at a time, in order.
  queue = queue.then(async () => {
    try {
      if (m.type === 'state') post({ id: m.id, result: await state() });
      else if (m.type === 'fetch') post({ id: m.id, result: await fetchAll() });
      else if (m.type === 'remove') post({ id: m.id, result: await remove() });
      else if (m.type === 'load') post({ id: m.id, result: await load() });
      else if (m.type === 'speak') {
        const p = await say(m.sentence, m.lang, m.index, m.safety, issued);
        const pcm = p.pcm;
        post(
          {
            id: m.id,
            result: {
              index: p.index,
              voice: p.voice,
              track: p.track,
              pcm,
              sampleRate: p.sample_rate,
              skew: p.skew,
            },
          },
          [pcm.buffer],
        );
        p.free();
      }
    } catch (e) {
      post({ id: m.id, error: code(e) });
    }
  });
};
