// The shared model store on the web (ADR-0030): models.dutiva.ca keeps
// one copy of each pinned public model file in its own private storage
// (the origin's OPFS), so a model downloaded by one Dutiva app in this
// browser is used by the others without a second download.
//
// This script runs inside the store's frame (frame.html), which a
// Dutiva app's page embeds hidden. Only *.dutiva.ca may frame it (the
// host's `frame-ancestors`), and only those origins' messages are
// answered here. Files arrive from the apps themselves: the first app
// to download a model offers its verified bytes; the store re-checks
// the hash itself before keeping them. Bytes leave as a transferable
// stream straight into the asking app's worker; the app checks the
// hash again before it loads the file. Only pinned public model files
// ever enter the store — never anything derived from a person.
//
// Messages in, on the window or on a port it was handed by `connect`:
//   {id, type: 'hello'}                    -> {id, ok}
//   {id, type: 'want', sha}                -> {id, ok, size}
//   {id, type: 'send', sha, from}          -> {id, ok, size, stream}
//   {id, type: 'give', sha, size, stream}  -> {id, ok}
//   {id, type: 'use', sha}                 -> {id, ok, apps}
//   {id, type: 'unuse', sha}               -> {id, ok, apps}
//   {id, type: 'apps', sha}                -> {id, apps}
// `connect` is sent on the window with a MessagePort transferred; the
// port inherits the connecting origin's product for `use`/`unuse`
// bookkeeping, then carries the same messages.
'use strict';

/** The files the store will ever hold, pinned by content (ADR-0030). */
const PINNED = {
  // Gemma 4 E2B's web build (Apache-2.0), the file every app's browser
  // assistant runs; the same pin as each app's gemma worker.
  '3a08e8d94e23b814ae5414469c370c503813949acb8ceaa17e4ebf8a35af35b5': {
    name: 'gemma-4-e2b',
    revision: '2e12bfd869b2962984f97a1f2a26807316d534cc',
    file: 'gemma-4-E2B-it-web.litertlm',
    size: 2008432640,
  },
  // Blink multilingual 64M int8 (MIT): memory retrieval's static neural
  // embedding table and tokenizer (ADR-0030 amended 2026-12-07).
  'ef35c27d219591f17dede1e0c14f4c5b9ccf5240faad4b1bb24bcbf51470b97d': {
    name: 'blink-multilingual-64M-int8',
    revision: 'be9afd08023ccaee679d5a8039c05dc16e3c6d38',
    file: 'tokenizer.json',
    size: 11647800,
  },
  '728507cfe6788644c6186c18d883c3804468cd14fa317d938a596c12b34df88d': {
    name: 'blink-multilingual-64M-int8',
    revision: 'be9afd08023ccaee679d5a8039c05dc16e3c6d38',
    file: 'model.safetensors',
    size: 64000088,
  },
  // The ear's models (ADR-0016): Wellness's on-device speech, English
  // (Moonshine) and French (Whisper), quantized encoder and decoder.
  'c6fc4b7bc5af75c0591fd157a1f3829b533d18e9769a888fd95a62e470dd4f4a': {
    name: 'moonshine-tiny-ONNX',
    revision: 'main',
    file: 'onnx/encoder_model_quantized.onnx',
    size: 7937661,
  },
  'eed87831c3a6103534aae7d47a5d485025c659a1323901513961c39fe8a1a367': {
    name: 'moonshine-tiny-ONNX',
    revision: 'main',
    file: 'onnx/decoder_model_merged_quantized.onnx',
    size: 20243286,
  },
  '2af4a414ca47aa30f61246017e5fe82b0a8d229281d1255ba666a2a7f6b84d19': {
    name: 'whisper-tiny',
    revision: 'main',
    file: 'onnx/encoder_model_quantized.onnx',
    size: 10124990,
  },
  '25e807a962b6349356d0ea5d0dfe530b7e5bf0e2a484aeca0359d03143faddd3': {
    name: 'whisper-tiny',
    revision: 'main',
    file: 'onnx/decoder_model_merged_quantized.onnx',
    size: 30719241,
  },
};

/** The store's folder in this origin's private file system. */
const DIR = 'models';

/** A port's product, set when its owner connected. */
const portProducts = new Map();

/** Writes in flight, per file: gives are taken one at a time. */
const writing = new Map();

/** Whether this store itself runs on a laptop (a local deploy), not on
 *  models.dutiva.ca: only then does it talk to local pages. */
const LOCAL = (() => {
  const host = self.location.hostname;
  return host === 'localhost' || host === '127.0.0.1' || host.endsWith('.localhost');
})();

/**
 * The connecting page's product, from its origin: `wellness.dutiva.ca`
 * -> `wellness`. `null` for anywhere the store will not talk to — only
 * the dutiva.ca site (any host of it) and, when the store itself runs in
 * a local deploy, the `*.localhost` hosts the same shape gives on a
 * laptop. The deployed store never answers a local page: anything on
 * the visitor's own machine could claim one.
 */
function productOf(origin) {
  try {
    const url = new URL(origin);
    const host = url.hostname;
    if (url.protocol === 'https:' && host.endsWith('.dutiva.ca')) {
      return host.slice(0, -'.dutiva.ca'.length);
    }
    if (!LOCAL) return null;
    if (host.endsWith('.localhost')) return host.slice(0, -'.localhost'.length);
    // A local deploy tells its origins apart by their port.
    if (host === 'localhost' || host === '127.0.0.1') {
      return url.port ? `${host}:${url.port}` : host;
    }
    return null;
  } catch (e) {
    return null;
  }
}

async function dir() {
  const root = await navigator.storage.getDirectory();
  return root.getDirectoryHandle(DIR, { create: true });
}

async function fileIn(d, name) {
  try {
    return await d.getFileHandle(name);
  } catch (e) {
    return null;
  }
}

/** The manifest: which pinned files the store holds and which apps list
 * each one ({version, files: {sha: {name, revision, size, apps}}}). */
async function manifest() {
  const h = await fileIn(await dir(), 'manifest.json');
  if (!h) return { version: 1, files: {} };
  try {
    const m = JSON.parse(await (await h.getFile()).text());
    return m && m.files ? m : { version: 1, files: {} };
  } catch (e) {
    return { version: 1, files: {} };
  }
}

async function saveManifest(m) {
  const h = await (await dir()).getFileHandle('manifest.json', { create: true });
  const w = await h.createWritable();
  await w.write(JSON.stringify(m));
  await w.close();
}

async function want(msg) {
  const p = PINNED[msg.sha];
  if (!p) return { ok: false };
  const m = await manifest();
  if (!m.files[msg.sha]) return { ok: false };
  return { ok: true, size: m.files[msg.sha].size };
}

/** The stored bytes from `from` on, as a transferable stream. */
async function send(msg) {
  const p = PINNED[msg.sha];
  if (!p) return { ok: false };
  const m = await manifest();
  const entry = m.files[msg.sha];
  if (!entry) return { ok: false };
  const h = await fileIn(await dir(), msg.sha);
  if (!h) return { ok: false };
  const f = await h.getFile();
  const from = typeof msg.from === 'number' && msg.from >= 0 ? Math.floor(msg.from) : 0;
  if (f.size !== entry.size || from >= f.size) return { ok: false };
  return { ok: true, size: entry.size, stream: f.slice(from).stream() };
}

/** Bytes an app offers: kept only if they hash to the pin they name. */
async function give(msg, product) {
  const p = PINNED[msg.sha];
  if (!p || !msg.stream || msg.size !== p.size) return { ok: false };
  const d = await dir();
  const part = await d.getFileHandle(msg.sha + '.part', { create: true });
  const w = await part.createWritable();
  try {
    await msg.stream.pipeTo(w);
    const f = await part.getFile();
    if (f.size !== p.size || (await sha256File(f)) !== msg.sha) {
      await d.removeEntry(msg.sha + '.part');
      return { ok: false };
    }
    await part.move(msg.sha);
    const m = await manifest();
    const apps = new Set(m.files[msg.sha]?.apps || []);
    apps.add(product);
    m.files[msg.sha] = { name: p.name, revision: p.revision, size: p.size, apps: [...apps] };
    await saveManifest(m);
    return { ok: true };
  } catch (e) {
    try {
      await d.removeEntry(msg.sha + '.part');
    } catch (gone) {
      // Nothing to clean.
    }
    return { ok: false };
  }
}

/** An app starts listing a file it took or gave (for "also used by"). */
async function use(msg, product) {
  const m = await manifest();
  const entry = m.files[msg.sha];
  if (!PINNED[msg.sha] || !entry) return { ok: false };
  if (!entry.apps.includes(product)) {
    entry.apps.push(product);
    await saveManifest(m);
  }
  return { ok: true, apps: entry.apps };
}

/**
 * An app stops listing a file (it removed its own copy). The stored
 * copy goes only when no app still lists it (ADR-0030).
 */
async function unuse(msg, product) {
  const m = await manifest();
  const entry = m.files[msg.sha];
  if (!entry) return { ok: true, apps: [] };
  entry.apps = entry.apps.filter((a) => a !== product);
  if (entry.apps.length === 0) {
    delete m.files[msg.sha];
    await saveManifest(m);
    try {
      await (await dir()).removeEntry(msg.sha);
    } catch (e) {
      // Already gone.
    }
  } else {
    await saveManifest(m);
  }
  return { ok: true, apps: entry.apps };
}

async function apps(msg) {
  const entry = (await manifest()).files[msg.sha];
  return { apps: entry ? entry.apps : [] };
}

/** One message, from the window or a port; `reply` posts the answer. */
async function onMessage(msg, product, reply) {
  let out;
  switch (msg && msg.type) {
    case 'hello':
      out = { ok: true };
      break;
    case 'want':
      out = await want(msg);
      break;
    case 'send':
      out = await send(msg);
      break;
    case 'give':
      out = await queued(msg.sha, () => give(msg, product));
      break;
    case 'use':
      out = await queued(msg.sha, () => use(msg, product));
      break;
    case 'unuse':
      out = await queued(msg.sha, () => unuse(msg, product));
      break;
    case 'apps':
      out = await apps(msg);
      break;
    default:
      out = { ok: false };
  }
  reply(Object.assign({ id: msg.id }, out), out.stream ? [out.stream] : []);
}

/** Runs [job] after whatever was queued for the file before it. */
function queued(sha, job) {
  const run = (writing.get(sha) || Promise.resolve()).then(job, job);
  writing.set(
    sha,
    run.catch(() => {}),
  );
  return run;
}

self.onmessage = (event) => {
  const msg = event.data || {};
  const product = productOf(event.origin);
  if (!product) return;
  if (msg.type === 'connect') {
    for (const port of event.ports || []) {
      portProducts.set(port, product);
      port.onmessage = (e) =>
        onMessage(e.data, portProducts.get(port), (out, transfers) =>
          port.postMessage(out, transfers),
        );
    }
    return;
  }
  onMessage(msg, product, (out, transfers) =>
    event.source.postMessage(out, event.origin, transfers),
  );
};

// ── SHA-256 over a File's slices (WebCrypto has no streaming digest;
// the same arithmetic as each app's gemma worker keeps, run async). ──

const K = new Uint32Array([
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
]);

function blocks(h, w, view, from, count) {
  for (let b = 0; b < count; b++) {
    const o = from + b * 64;
    for (let i = 0; i < 16; i++) w[i] = view.getUint32(o + i * 4);
    for (let i = 16; i < 64; i++) {
      const x = w[i - 15];
      const y = w[i - 2];
      const s0 = ((x >>> 7) | (x << 25)) ^ ((x >>> 18) | (x << 14)) ^ (x >>> 3);
      const s1 = ((y >>> 17) | (y << 15)) ^ ((y >>> 19) | (y << 13)) ^ (y >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) | 0;
    }
    let a = h[0];
    let bb = h[1];
    let c = h[2];
    let d = h[3];
    let e = h[4];
    let f = h[5];
    let g = h[6];
    let hh = h[7];
    for (let i = 0; i < 64; i++) {
      const S1 = ((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7));
      const t1 = (hh + S1 + ((e & f) ^ (~e & g)) + K[i] + w[i]) | 0;
      const S0 = ((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10));
      const t2 = (S0 + ((a & bb) ^ (a & c) ^ (bb & c))) | 0;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) | 0;
      d = c;
      c = bb;
      bb = a;
      a = (t1 + t2) | 0;
    }
    h[0] = (h[0] + a) | 0;
    h[1] = (h[1] + bb) | 0;
    h[2] = (h[2] + c) | 0;
    h[3] = (h[3] + d) | 0;
    h[4] = (h[4] + e) | 0;
    h[5] = (h[5] + f) | 0;
    h[6] = (h[6] + g) | 0;
    h[7] = (h[7] + hh) | 0;
  }
}

/** The hex SHA-256 of [file], read a slice at a time. */
async function sha256File(file) {
  const h = new Int32Array([
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ]);
  const w = new Int32Array(64);
  const slice = 8 * 1024 * 1024;
  const size = file.size;
  let at = 0;
  while (size - at >= 64) {
    const want = Math.min(slice, Math.floor((size - at) / 64) * 64);
    const buf = new Uint8Array(await file.slice(at, at + want).arrayBuffer());
    if (buf.length !== want) throw new Error('read');
    blocks(h, w, new DataView(buf.buffer), 0, want / 64);
    at += want;
  }
  const rest = size - at;
  const tail = new Uint8Array(rest + 9 > 64 ? 128 : 64);
  if (rest > 0) {
    tail.set(new Uint8Array(await file.slice(at).arrayBuffer()).subarray(0, rest));
  }
  tail[rest] = 0x80;
  const tv = new DataView(tail.buffer);
  const bits = size * 8;
  tv.setUint32(tail.length - 8, Math.floor(bits / 0x100000000));
  tv.setUint32(tail.length - 4, bits >>> 0);
  blocks(h, w, tv, 0, tail.length / 64);
  return Array.from(h, (x) => (x >>> 0).toString(16).padStart(8, '0')).join('');
}
