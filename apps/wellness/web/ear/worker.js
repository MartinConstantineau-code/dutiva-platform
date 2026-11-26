// Mira's ear on the device, in the browser (ADR-0008, parity with the
// phone app's on-device recognizer): a small speech model turns one
// phrase into text inside this worker, so dictation and calls listen
// without the speech service and without the page's thread.
//
// - English: Moonshine tiny (27M parameters, about 28 MB at 8 bits),
//   made for phones. French: Whisper tiny (39M, about 41 MB at 8 bits).
//   Only one is loaded at a time, to spare a phone's memory. Measured in
//   Chrome on a laptop, warm: a 4 s English phrase in 0.24 s, a 6 s
//   French one in 1.5 s; Whisper base heard French as well but took
//   3.8 s, too slow on a phone (2026-11-21). French Moonshine stopped
//   after the first word.
// - The models come from Hugging Face the first time and stay in the
//   browser's cache (`transformers-cache`). Audio never leaves this
//   worker: only the model files are fetched.
// - ONNX Runtime runs on the CPU (WebAssembly with SIMD), on one thread:
//   with two or four, loading Whisper stalled for good in Chrome
//   (2026-11-21). Its files are served by the app (`vendor/`, fetched by
//   tool/fetch_web_ear.sh), never a CDN: the site's scripts are its own.
//
// Messages in: {type:'kept', id, lang} | {type:'load', lang} |
//   {type:'run', id, lang, audio: Float32Array (16 kHz mono)} |
//   {type:'store', port} (a MessagePort to the shared store's frame on
//   models.dutiva.ca, or null when sharing is off; ADR-0030). With a
//   port, a model load asks the store first: a copy kept by another
//   Dutiva app lands in this cache without a fetch; files fetched here
//   are offered to the store after.
// Messages out: {type:'kept', id, value} | {type:'progress', lang, p} |
//   {type:'loaded', lang} | {type:'failed', lang, error} |
//   {type:'text', id, text} | {type:'error', id, error}.

import { env, pipeline } from './vendor/transformers.min.js';

const vendor = (name) => new URL(`./vendor/${name}`, import.meta.url).href;

env.allowLocalModels = false;
env.useBrowserCache = true;
// The runtime's own files are fetched as they are, never rewrapped as a
// `blob:` script: the site's policy runs only its own scripts.
env.useWasmCache = false;
// The plain CPU build (14 MB), not the one built for WebGPU.
env.backends.onnx.wasm.wasmPaths = {
  mjs: vendor('ort-wasm-simd-threaded.mjs'),
  wasm: vendor('ort-wasm-simd-threaded.wasm'),
};
// One thread: more stalled the model's load (see above).
env.backends.onnx.wasm.numThreads = 1;

/** The model for each language, at 8 bits (the CPU's fast path). */
const MODELS = {
  en: { id: 'onnx-community/moonshine-tiny-ONNX', run: {} },
  fr: {
    id: 'onnx-community/whisper-tiny',
    run: { language: 'french', task: 'transcribe' },
  },
};

let loaded = null; // { lang, asr }
let loading = null; // { lang, promise }

// ── The shared store (ADR-0030) ──────────────────────────────────────

let storePort = null;
let storeSeq = 0;
const storeCalls = new Map();

function storeOn(event) {
  const m = event.data || {};
  if (m.type === 'off') {
    storePort = null;
    return;
  }
  const done = storeCalls.get(m.id);
  if (done) {
    storeCalls.delete(m.id);
    done(m);
  }
}

/** A request to the store's frame; null when there's no port or answer. */
function storeAsk(msg, transfers) {
  const p = storePort;
  if (!p) return Promise.resolve(null);
  const id = ++storeSeq;
  return new Promise((resolve) => {
    storeCalls.set(id, resolve);
    p.postMessage({ id, ...msg }, transfers || []);
    setTimeout(() => {
      if (storeCalls.delete(id)) resolve(null);
    }, 120000);
  });
}

/**
 * The files each language's model needs, pinned by content for the
 * shared store (the store's own list on models.dutiva.ca names the same
 * hashes). `url` is the address transformers.js caches them under.
 */
const SHARED = {
  en: [
    {
      sha: 'c6fc4b7bc5af75c0591fd157a1f3829b533d18e9769a888fd95a62e470dd4f4a',
      size: 7937661,
      url: 'https://huggingface.co/onnx-community/moonshine-tiny-ONNX/resolve/main/onnx/encoder_model_quantized.onnx',
    },
    {
      sha: 'eed87831c3a6103534aae7d47a5d485025c659a1323901513961c39fe8a1a367',
      size: 20243286,
      url: 'https://huggingface.co/onnx-community/moonshine-tiny-ONNX/resolve/main/onnx/decoder_model_merged_quantized.onnx',
    },
  ],
  fr: [
    {
      sha: '2af4a414ca47aa30f61246017e5fe82b0a8d229281d1255ba666a2a7f6b84d19',
      size: 10124990,
      url: 'https://huggingface.co/onnx-community/whisper-tiny/resolve/main/onnx/encoder_model_quantized.onnx',
    },
    {
      sha: '25e807a962b6349356d0ea5d0dfe530b7e5bf0e2a484aeca0359d03143faddd3',
      size: 30719241,
      url: 'https://huggingface.co/onnx-community/whisper-tiny/resolve/main/onnx/decoder_model_merged_quantized.onnx',
    },
  ],
};

const earCache = () => caches.open(env.cacheKey || 'transformers-cache');

/**
 * Files the store already has land in this app's cache without a fetch.
 * A miss anywhere means the usual download, silent to the person.
 */
async function fromStore(lang) {
  if (!storePort || typeof caches === 'undefined') return;
  const cache = await earCache();
  for (const f of SHARED[lang] || []) {
    if (await cache.match(f.url)) continue;
    const has = await storeAsk({ type: 'want', sha: f.sha });
    if (!has || !has.ok) continue;
    const got = await storeAsk({ type: 'send', sha: f.sha, from: 0 });
    if (!got || !got.ok || !got.stream) continue;
    await cache.put(f.url, new Response(got.stream));
    await storeAsk({ type: 'use', sha: f.sha });
  }
}

/** Files this app fetched are offered to the store for the others. */
async function toStore(lang) {
  if (!storePort || typeof caches === 'undefined') return;
  const cache = await earCache();
  for (const f of SHARED[lang] || []) {
    const res = await cache.match(f.url);
    if (!res || !res.body) continue;
    await storeAsk({ type: 'give', sha: f.sha, size: f.size, stream: res.body }, [res.body]);
  }
}

function model(lang) {
  const m = MODELS[lang];
  if (!m) throw new Error(`no model for ${lang}`);
  return m;
}

/** The model's files are already in the browser's cache. */
async function kept(lang) {
  const { id } = model(lang);
  if (loaded?.lang === lang) return true;
  if (typeof caches === 'undefined') return false;
  const cache = await caches.open(env.cacheKey || 'transformers-cache');
  const names = (await cache.keys()).map((r) => r.url);
  // Both halves of the model (the encoder and the decoder), whole.
  return ['encoder_model_quantized.onnx', 'decoder_model_merged_quantized.onnx'].every((f) =>
    names.some((u) => u.includes(`/${id}/`) && u.endsWith(f)),
  );
}

function load(lang) {
  if (loaded?.lang === lang) return Promise.resolve(loaded.asr);
  if (loading?.lang === lang) return loading.promise;
  const { id } = model(lang);
  const files = new Map();
  const promise = (async () => {
    // One model in memory at a time.
    const old = loaded;
    loaded = null;
    if (old) await old.asr.dispose?.();
    await fromStore(lang);
    const asr = await pipeline('automatic-speech-recognition', id, {
      device: 'wasm',
      dtype: 'q8',
      progress_callback: (e) => {
        if (e.status !== 'progress' || !e.total) return;
        files.set(e.file, [e.loaded, e.total]);
        let done = 0;
        let all = 0;
        for (const [l, t] of files.values()) {
          done += l;
          all += t;
        }
        self.postMessage({ type: 'progress', lang, p: all ? done / all : 0 });
      },
    });
    loaded = { lang, asr };
    toStore(lang).catch(() => {});
    return asr;
  })();
  loading = { lang, promise };
  promise.then(
    () => self.postMessage({ type: 'loaded', lang }),
    (e) => self.postMessage({ type: 'failed', lang, error: String(e?.message || e) }),
  ).finally(() => {
    if (loading?.promise === promise) loading = null;
  });
  return promise;
}

self.onmessage = async (event) => {
  const m = event.data;
  try {
    switch (m.type) {
      case 'store':
        // The page hands over the shared store's port (or takes it back).
        if (storePort) storePort.onmessage = null;
        storePort = m.port || null;
        if (storePort) storePort.onmessage = storeOn;
        break;
      case 'kept':
        self.postMessage({ type: 'kept', id: m.id, value: await kept(m.lang) });
        break;
      case 'load':
        load(m.lang).catch(() => {});
        break;
      case 'run': {
        const asr = await load(m.lang);
        const out = await asr(m.audio, model(m.lang).run);
        const text = Array.isArray(out) ? out.map((o) => o.text).join(' ') : out?.text;
        self.postMessage({ type: 'text', id: m.id, text: (text || '').trim() });
        break;
      }
    }
  } catch (e) {
    if (m.id !== undefined) {
      self.postMessage({ type: 'error', id: m.id, error: String(e?.message || e) });
    }
  }
};
