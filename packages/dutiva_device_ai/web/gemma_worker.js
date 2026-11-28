// Gemma 4 on this device, in the browser: one worker for every product
// (installed into each app's `web/mind/` by tool/fetch_web_gemma.sh).
// Wellness's Mira (ADR-0016) and Invest's Tally (ADR-0015) run the same
// model the same way. Gemma 4 E2B's web build, downloaded once into the
// site's private storage (the origin's private file system), checked by
// SHA-256, run by Google's LiteRT-LM on the device's GPU (WebGPU). The
// rules stay each app's core's: it builds every turn (the prompt, the
// crisis rule, the history), and this worker only downloads, checks and
// runs the model. The model's own chat format is applied by LiteRT-LM.
//
// - The model: litert-community's web build of Gemma 4 E2B, pinned to a
//   revision and its hash (Apache-2.0, not gated). 2.0 GB. An app may
//   name a mirror for the file; the hash still has to match.
// - The download resumes where it stopped (an HTTP range), while the
//   app is open; nothing but the model is fetched.
// - Offered where it can run: WebGPU, and 8 GB of memory where the
//   browser says (Chrome rounds and caps it at 8), and room for the file.
// - The runtime (`vendor/`, tool/fetch_web_gemma.sh) is served by the
//   app, never a CDN: the site's scripts are its own.
//
// Messages in: {id, type: 'state' | 'remove'} |
//   {id, type: 'download', url?, token?} (a mirror for the file, and the
//   person's own Hugging Face token, sent only to Hugging Face) |
//   {id, type: 'stream', body} (a turn: {messages, temperature}, the
//   core's lines) | {id, type: 'cancel'} (stop that turn there) |
//   {type: 'store', port} (a MessagePort to the shared store's frame on
//   models.dutiva.ca, or null when the person switches sharing off;
//   ADR-0030). With a port, a download asks the store first: a copy kept
//   by another Dutiva app arrives as a transferable stream, is checked
//   by SHA-256 like any source, and a miss or a failed check falls back
//   to the download, silent to the person. A downloaded file is offered
//   to the store after its check, and its removal is unlisted there.
// Messages out: {id, result} (a state, or {status, body} once a turn
//   ends) | {type: 'piece', id, text} (a turn's words as they come) |
//   {type: 'update', state} (the download as it moves).
//
// A hand-off, never a server (ADR-0018 amended, 2026-11-22): the page's
// device_ai.js posts the turn here and shows the words as they arrive.
'use strict';

importScripts('vendor/litertlm.js');

const MODEL = {
  name: 'gemma-4-e2b',
  url:
    'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/' +
    '2e12bfd869b2962984f97a1f2a26807316d534cc/gemma-4-E2B-it-web.litertlm',
  file: 'gemma-4-E2B-it-web.litertlm',
  size: 2008432640,
  sha256: '3a08e8d94e23b814ae5414469c370c503813949acb8ceaa17e4ebf8a35af35b5',
};
/** The model's folder in the origin's private file system. */
const DIR = 'gemma';
/** Room kept free beyond the file, so the browser isn't left full. */
const SPARE = 300 * 1024 * 1024;
/** How long a turn may take: under the core's own wait (180 s). */
const TURN_MS = 170000;

let downloading = null; // {done, abort}
let failed = null; // why the last download stopped
let engine = null; // Promise<Engine>

// ── The shared store's port (ADR-0030) ───────────────────────────────

let storePort = null;
let storeSeq = 0;
const storeCalls = new Map();

function storeOn(event) {
  const m = event.data || {};
  if (m.type === 'off') {
    // The person switched sharing off on the page.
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

/** The other Dutiva apps listing the file, for "also used by". */
async function storeApps() {
  const a = await storeAsk({ type: 'apps', sha: MODEL.sha256 });
  return (a && a.apps) || [];
}

const post = (m) => self.postMessage(m);
const update = async () => post({ type: 'update', state: await state() });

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

/** The checked model's handle, or null. */
async function checked() {
  const d = await dir();
  const ok = await fileIn(d, 'checked.json');
  const f = await fileIn(d, MODEL.file);
  if (!ok || !f) return null;
  try {
    const mark = JSON.parse(await (await ok.getFile()).text());
    if (mark.sha256 !== MODEL.sha256) return null;
    return (await f.getFile()).size === MODEL.size ? f : null;
  } catch (e) {
    return null;
  }
}

/** Why this browser can't run it, or null. */
async function shortfall(have) {
  if (!('gpu' in navigator)) return 'webgpu';
  let adapter = null;
  try {
    adapter = await navigator.gpu.requestAdapter({ powerPreference: 'high-performance' });
  } catch (e) {
    adapter = null;
  }
  if (!adapter) return 'webgpu';
  const memory = navigator.deviceMemory;
  if (typeof memory === 'number' && memory < 8) return 'memory';
  if (have < MODEL.size && navigator.storage?.estimate) {
    const { quota = 0, usage = 0 } = await navigator.storage.estimate();
    if (quota - usage < MODEL.size - have + SPARE) return 'room';
  }
  return null;
}

async function partSize() {
  const p = await fileIn(await dir(), MODEL.file + '.part');
  return p ? (await p.getFile()).size : 0;
}

async function state() {
  const base = { model: MODEL.name, total: MODEL.size };
  if (await checked()) {
    return { ...base, state: 'ready', done: MODEL.size, held: true, apps: await storeApps() };
  }
  if (downloading) return { ...base, state: downloading.state, done: downloading.done };
  const have = await partSize();
  const why = await shortfall(have);
  if (why) return { ...base, state: 'unsupported', why, done: 0 };
  if (failed) return { ...base, state: 'failed', why: failed, done: have };
  return { ...base, state: 'absent', done: have };
}

async function download(url, token) {
  if (downloading || (await checked())) return state();
  failed = null;
  const why = await shortfall(await partSize());
  if (why) return state();
  // Kept when the browser is short of room, rather than cleared first.
  try {
    await navigator.storage.persist?.();
  } catch (e) {
    // The download goes ahead; the browser may still keep it.
  }
  const abort = new AbortController();
  downloading = { state: 'downloading', done: await partSize(), abort };
  // The shared store first (ADR-0030): another Dutiva app on this browser
  // may hold the file already. A miss or a failed check means our own
  // download, silent to the person.
  if (!(await runShared(abort)) && !abort.signal.aborted) {
    run(abort, source(url), token).catch(() => {});
  } else {
    downloading = null;
    update();
  }
  return state();
}

/** Where the file comes from: the app's mirror (https only), else Hugging Face. */
function source(url) {
  try {
    if (url && new URL(url).protocol === 'https:') return url;
  } catch (e) {
    // Not an address: Hugging Face.
  }
  return MODEL.url;
}

/** The bytes of a reader into the file, from where it stops. */
async function fill(out, at, reader) {
  let told = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    out.write(value, { at });
    at += value.byteLength;
    downloading.done = at;
    if (Date.now() - told > 500) {
      told = Date.now();
      update();
    }
  }
  out.flush();
  return at;
}

/** The file whole: size, then the hash; kept and marked, else emptied. */
async function finish(d, part, out) {
  if (out.getSize() !== MODEL.size) throw new Error('size');
  downloading.state = 'checking';
  update();
  const hash = sha256Handle(out, MODEL.size);
  if (hash !== MODEL.sha256) {
    out.truncate(0);
    throw new Error('hash');
  }
  out.close();
  await part.move(MODEL.file);
  const mark = await (await d.getFileHandle('checked.json', { create: true })).createWritable();
  await mark.write(JSON.stringify({ sha256: MODEL.sha256, size: MODEL.size }));
  await mark.close();
}

/** The store's copy, if it has one: true when the file is kept. */
async function runShared(abort) {
  const have = await storeAsk({ type: 'want', sha: MODEL.sha256 });
  if (!have || !have.ok) return false;
  let out = null;
  try {
    const d = await dir();
    const part = await d.getFileHandle(MODEL.file + '.part', { create: true });
    out = await part.createSyncAccessHandle();
    let at = out.getSize();
    if (at < MODEL.size) {
      const got = await storeAsk({ type: 'send', sha: MODEL.sha256, from: at });
      if (!got || !got.ok || !got.stream) return false;
      const reader = got.stream.getReader();
      await fill(out, at, {
        read: () =>
          abort.signal.aborted ? Promise.reject(new Error('aborted')) : reader.read(),
      });
    }
    await finish(d, part, out);
    out = null;
    await storeAsk({ type: 'use', sha: MODEL.sha256 });
    return true;
  } catch (e) {
    // Silent (ADR-0030): the download that follows is the usual one.
    return false;
  } finally {
    if (out) {
      try {
        out.close();
      } catch (closed) {
        // Already closed.
      }
    }
  }
}

/** A checked download is offered to the store for the other apps. */
async function offer() {
  const h = await checked();
  if (!h) return;
  const f = await h.getFile();
  const stream = f.stream();
  await storeAsk({ type: 'give', sha: MODEL.sha256, size: f.size, stream }, [stream]);
}

async function run(abort, url, token) {
  const d = await dir();
  const part = await d.getFileHandle(MODEL.file + '.part', { create: true });
  const out = await part.createSyncAccessHandle();
  try {
    let at = out.getSize();
    if (at < MODEL.size) {
      const headers = at > 0 ? { Range: `bytes=${at}-` } : {};
      if (token && new URL(url).host === 'huggingface.co') headers.Authorization = `Bearer ${token}`;
      const res = await fetch(url, {
        headers,
        signal: abort.signal,
        credentials: 'omit',
        referrerPolicy: 'no-referrer',
      });
      if (res.status === 200 && at > 0) {
        out.truncate(0);
        at = 0;
      } else if (res.status === 401 || res.status === 403) {
        throw new Error('needs_access');
      } else if (!res.ok) {
        throw new Error(`http_${res.status}`);
      }
      await fill(out, at, res.body.getReader());
    }
    await finish(d, part, out);
    offer().catch(() => {});
  } catch (e) {
    try {
      out.close();
    } catch (closed) {
      // Already closed.
    }
    if (!abort.signal.aborted) failed = e && e.message ? e.message : 'network';
  } finally {
    downloading = null;
    update();
  }
}

async function remove() {
  if (downloading) {
    downloading.abort.abort();
    // The download closes its file before it lets go of it.
    while (downloading) await new Promise((r) => setTimeout(r, 50));
  }
  failed = null;
  dropKept();
  if (engine) {
    try {
      await (await engine).delete();
    } catch (e) {
      // Gone either way.
    }
    engine = null;
  }
  const root = await navigator.storage.getDirectory();
  try {
    await root.removeEntry(DIR, { recursive: true });
  } catch (e) {
    // Nothing to remove.
  }
  // The store's copy goes only when no app still lists it (ADR-0030);
  // who keeps it comes back for the "still used by" line.
  const un = await storeAsk({ type: 'unuse', sha: MODEL.sha256 });
  return { ...(await state()), keptBy: (un && un.apps) || [] };
}

function load() {
  if (!engine) {
    engine = (async () => {
      const handle = await checked();
      if (!handle) throw new Error('missing');
      const vendor = new URL('vendor/', self.location.href).href;
      // The runtime's own files, from the app (its loader would look
      // beside this worker).
      self.Module = { locateFile: (name) => vendor + name };
      await LiteRTLM.loadLiteRtLm(vendor);
      return LiteRTLM.Engine.create({
        model: await handle.getFile(),
        mainExecutorSettings: { maxNumTokens: 4096 },
      });
    })();
    engine.catch(() => {
      engine = null;
    });
  }
  return engine;
}

/** Turns running now, by id: cancelled on the page's word. */
const turns = new Map();

/** The text of a reply or a piece of one (a string, or text parts). */
function said_(m) {
  const c = m && m.content;
  if (typeof c === 'string') return c;
  if (!Array.isArray(c)) return '';
  return c
    .filter((p) => p && p.type === 'text')
    .map((p) => p.text)
    .join('');
}

/**
 * The conversation of the last reply, kept: the next turn that starts
 * with exactly what it has read (the same instructions, the same talk)
 * sends only its new words, instead of the model reading it all again.
 * Any other turn starts a conversation of its own.
 */
let kept = null; // {key, talk, conversation}

function dropKept() {
  if (kept) {
    kept.conversation.delete().catch(() => {});
    kept = null;
  }
}

function sameTalk(a, b) {
  if (a.length !== b.length) return false;
  return a.every((m, i) => m.role === b[i].role && m.content.trim() === b[i].content.trim());
}

/** One turn, as the core built it: its words go out as they come. */
async function stream(id, body) {
  let req;
  try {
    req = JSON.parse(body);
  } catch (e) {
    return { status: 400, body: '{"error":"bad_request"}' };
  }
  const messages = Array.isArray(req.messages) ? req.messages : [];
  const last = messages[messages.length - 1];
  if (!last || last.role !== 'user') return { status: 400, body: '{"error":"no_message"}' };
  if (!(await checked())) return { status: 404, body: '{"error":"model_missing"}' };
  let eng;
  try {
    eng = await load();
  } catch (e) {
    return { status: 503, body: '{"error":"cant_start"}' };
  }
  const text = (m) => (typeof m.content === 'string' ? m.content : '');
  const system = messages.filter((m) => m.role === 'system').map(text).join('\n\n');
  const earlier = messages
    .slice(0, -1)
    .filter((m) => m.role !== 'system')
    .map((m) => ({ role: m.role === 'assistant' ? 'assistant' : 'user', content: text(m) }));
  const temperature = typeof req.temperature === 'number' ? req.temperature : 0.7;
  const key = `${temperature}\u0000${system}`;
  for (let attempt = 0; ; attempt++) {
    let conversation;
    let reused = false;
    if (kept && kept.key === key && sameTalk(kept.talk, earlier)) {
      conversation = kept.conversation;
      kept = null;
      reused = true;
    } else {
      dropKept();
      const preface = [
        ...(system ? [{ role: 'system', content: system }] : []),
        ...earlier.map((m) => ({ role: m.role === 'assistant' ? 'model' : 'user', content: m.content })),
      ];
      conversation = await eng.createConversation({
        preface: { messages: preface },
        sessionConfig: {
          samplerParams: { type: LiteRTLM.SamplerType.TOP_P, k: 64, p: 0.95, temperature },
        },
      });
    }
    turns.set(id, conversation);
    const timer = setTimeout(() => conversation.cancel(), TURN_MS);
    let said = '';
    try {
      const reader = conversation.sendMessageStreaming({ role: 'user', content: text(last) }).getReader();
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        const piece = said_(value);
        if (piece) {
          said += piece;
          post({ type: 'piece', id, text: piece });
        }
      }
    } catch (e) {
      clearTimeout(timer);
      conversation.delete().catch(() => {});
      // Cancelled on the page's word: what arrived is the reply.
      if (!turns.has(id)) return { status: 200, body: '{}' };
      turns.delete(id);
      // A kept conversation that is full: once more, from the start.
      if (reused && !said && attempt === 0) continue;
      return { status: 500, body: '{"error":"model"}' };
    }
    clearTimeout(timer);
    const whole = turns.has(id);
    turns.delete(id);
    if (whole) {
      kept = {
        key,
        talk: [...earlier, { role: 'user', content: text(last) }, { role: 'assistant', content: said }],
        conversation,
      };
    } else {
      conversation.delete().catch(() => {});
    }
    return { status: 200, body: '{}' };
  }
}

self.onmessage = async (event) => {
  const { id, type, body } = event.data || {};
  let result;
  try {
    if (type === 'store') {
      // The page hands over the shared store's port (or takes it back).
      if (storePort) storePort.onmessage = null;
      storePort = event.data.port || null;
      if (storePort) storePort.onmessage = storeOn;
      return;
    }
    if (type === 'state') result = await state();
    else if (type === 'download') result = await download(event.data.url, event.data.token);
    else if (type === 'remove') result = await remove();
    else if (type === 'stream') result = await stream(id, body);
    else if (type === 'warm') {
      // Loads the model ahead of the first turn when its file is here.
      result = { warm: !!(await checked()) && !!(await load()) };
    }
    else if (type === 'cancel') {
      const c = turns.get(id);
      turns.delete(id);
      if (c) c.cancel();
      return;
    } else return;
  } catch (e) {
    result = type === 'stream' ? { status: 500, body: '{"error":"model"}' } : await state();
  }
  post({ id, result });
};

// ── SHA-256, read through the file a slice at a time (WebCrypto has no
// streaming digest, and the file is 2 GB). ─────────────────────────────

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

/** The hex SHA-256 of a file's first `size` bytes, through its handle. */
function sha256Handle(handle, size) {
  const h = new Int32Array([
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ]);
  const w = new Int32Array(64);
  const slice = 8 * 1024 * 1024;
  const buf = new Uint8Array(slice);
  const view = new DataView(buf.buffer);
  let at = 0;
  while (size - at >= 64) {
    const want = Math.min(slice, Math.floor((size - at) / 64) * 64);
    const got = handle.read(buf.subarray(0, want), { at });
    if (got !== want) throw new Error('read');
    blocks(h, w, view, 0, want / 64);
    at += want;
  }
  // The tail, the 0x80 marker and the length in bits.
  const rest = size - at;
  const tail = new Uint8Array(rest + 9 > 64 ? 128 : 64);
  if (rest > 0 && handle.read(tail.subarray(0, rest), { at }) !== rest) throw new Error('read');
  tail[rest] = 0x80;
  const tv = new DataView(tail.buffer);
  const bits = size * 8;
  tv.setUint32(tail.length - 8, Math.floor(bits / 0x100000000));
  tv.setUint32(tail.length - 4, bits >>> 0);
  blocks(h, w, tv, 0, tail.length / 64);
  return Array.from(h, (x) => (x >>> 0).toString(16).padStart(8, '0')).join('');
}
