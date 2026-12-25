// A model in this browser for an app's assistant (ADR-0018 amended,
// 2026-11-22; the dutiva_device_ai package's web side calls
// `self.dutivaDeviceAi`). Copied into each app's web/ as device_ai.js;
// tool/check_pwa.dart keeps the copies the same as this one.
//
// - Built in: Chrome's own model (the Prompt API, `LanguageModel`), on a
//   desktop Chrome that has it. Chrome fetches it the first time.
// - Gemma: Gemma 4 E2B's web build, run by Google's LiteRT-LM on WebGPU in
//   a worker (mind/worker.js, installed with its runtime by
//   tool/fetch_web_gemma.sh): downloaded once into this site's private
//   storage, resumed where it stopped, checked by SHA-256. The worker
//   starts only when Gemma is asked about.
//
// A hand-off, never a server: the app's core builds every turn (after its
// crisis check) and files the whole reply; this runs the model and hands
// its words on as they come. Nothing here holds a rule.
//
// One copy per browser (ADR-0030): `self.dutivaModels` reaches the shared
// store on models.dutiva.ca through a hidden frame, so a model fetched by
// one Dutiva app is used by the others without a second download. The
// person's switch ("Share downloaded models with my other Dutiva apps")
// lives in this origin's own storage; off means the frame is never asked.
(function () {
  'use strict';

  function builtIn() {
    return typeof self.LanguageModel === 'undefined' ? null : self.LanguageModel;
  }

  function langOptions(lang) {
    return {
      expectedInputs: [{ type: 'text', languages: ['en', lang] }],
      expectedOutputs: [{ type: 'text', languages: [lang] }],
    };
  }

  /** `available`, `downloadable`, `downloading` or `unavailable`. */
  async function builtInStatus() {
    var lm = builtIn();
    if (!lm) return 'unavailable';
    try {
      var a = await lm.availability(langOptions('en'));
      return a === 'available' || a === 'downloadable' || a === 'downloading' ? a : 'unavailable';
    } catch (e) {
      return 'unavailable';
    }
  }

  /** Has Chrome fetch its model (it needs a click to start). */
  async function prepareBuiltIn() {
    var lm = builtIn();
    if (!lm) throw new Error('unavailable');
    var s = await lm.create(langOptions('en'));
    s.destroy();
  }

  // ── Sessions kept between turns ────────────────────────────────
  //
  // Most of a turn's wait on a device is the model reading: the
  // assistant's instructions, then the conversation. So what it has read
  // is kept. One session per instructions (and language) that has read
  // only them, copied for each new conversation; and the session of the
  // last reply, which the next turn takes when it starts with exactly what
  // that session has read, sending only its new words. Any other turn
  // starts from the instructions' copy; nothing is ever answered from a
  // conversation that isn't the one asked.

  var BASES = 2;
  var bases = new Map(); // key -> Promise of a session that read the instructions
  var kept = null; // {key, talk, session}: the last reply's session

  /** The turn's lines as the core built them: instructions, earlier talk, the words. */
  function split(lines) {
    var system = lines.filter(function (l) { return l.role === 'system'; })
      .map(function (l) { return l.content; }).join('\n\n');
    var talk = lines.filter(function (l) { return l.role !== 'system'; });
    var last = talk.pop();
    return { system: system, earlier: talk, words: last && last.role === 'user' ? last.content : '' };
  }

  function sameTalk(a, b) {
    if (a.length !== b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].role !== b[i].role || String(a[i].content).trim() !== String(b[i].content).trim()) return false;
    }
    return true;
  }

  function asPrompt(l) {
    return { role: l.role === 'assistant' ? 'assistant' : 'user', content: l.content };
  }

  function dropKept() {
    if (kept) {
      try { kept.session.destroy(); } catch (e) { /* gone */ }
      kept = null;
    }
  }

  /** A session that has read [system] only, made once and kept (the last two). */
  function baseFor(lm, lang, system) {
    var key = lang + '\u0000' + system;
    var b = bases.get(key);
    if (b) {
      bases.delete(key);
    } else {
      var opts = langOptions(lang);
      if (system) opts.initialPrompts = [{ role: 'system', content: system }];
      b = lm.create(opts);
      b.catch(function () { if (bases.get(key) === b) bases.delete(key); });
    }
    bases.set(key, b); // the newest last
    while (bases.size > BASES) {
      var oldest = bases.keys().next().value;
      var o = bases.get(oldest);
      bases.delete(oldest);
      o.then(function (x) { x.destroy(); }, function () {});
    }
    return b;
  }

  /** The session for a turn: the kept one when it has read all but the words. */
  async function sessionFor(lm, lang, turn, signal) {
    var key = lang + '\u0000' + turn.system;
    if (kept && kept.key === key && sameTalk(kept.talk, turn.earlier)) {
      var s = kept.session;
      kept = null;
      return { session: s, reused: true };
    }
    dropKept();
    var base = await baseFor(lm, lang, turn.system);
    var copy = await base.clone({ signal: signal });
    if (!turn.earlier.length) return { session: copy, reused: false };
    if (typeof copy.append === 'function') {
      await copy.append(turn.earlier.map(asPrompt), { signal: signal });
      return { session: copy, reused: false };
    }
    copy.destroy();
    var opts = langOptions(lang);
    opts.initialPrompts = (turn.system ? [{ role: 'system', content: turn.system }] : [])
      .concat(turn.earlier.map(asPrompt));
    opts.signal = signal;
    return { session: await lm.create(opts), reused: false };
  }

  /** Whether a session has room left for another turn. */
  function roomy(s) {
    var used = s.contextUsage !== undefined ? s.contextUsage : s.inputUsage;
    var room = s.contextWindow !== undefined ? s.contextWindow : s.inputQuota;
    return !(used > 0 && room > 0 && used > room * 0.75);
  }

  /**
   * Chrome's model's reply to a turn, piece by piece: each piece to
   * `onPiece` as it comes. [lines]: the turn as JSON, `system` first, the
   * person's words last. Returns {done, cancel}: `done` settles when the
   * reply is whole (or fails); `cancel` stops it there.
   */
  function streamBuiltIn(lines, lang, onPiece) {
    var abort = new AbortController();
    var done = (async function () {
      var lm = builtIn();
      if (!lm) throw new Error('unavailable');
      var turn = split(JSON.parse(lines));
      var key = lang + '\u0000' + turn.system;
      for (var attempt = 0; ; attempt++) {
        var got = await sessionFor(lm, lang, turn, abort.signal);
        var s = got.session;
        var said = '';
        try {
          var stream = s.promptStreaming(turn.words, { signal: abort.signal });
          for await (var piece of stream) {
            if (piece) {
              said += piece;
              onPiece(String(piece));
            }
          }
        } catch (e) {
          s.destroy();
          if (abort.signal.aborted) return;
          // A kept session that is full: once more, from the instructions.
          if (got.reused && !said && attempt === 0) continue;
          throw e;
        }
        if (abort.signal.aborted || !roomy(s)) {
          s.destroy();
        } else {
          kept = {
            key: key,
            talk: turn.earlier.concat([{ role: 'user', content: turn.words }, { role: 'assistant', content: said }]),
            session: s,
          };
        }
        return;
      }
    })();
    return { done: done, cancel: function () { abort.abort(); } };
  }

  // ── The shared store: models.dutiva.ca, framed (ADR-0030) ─────────
  //
  // The store origin keeps one copy of each pinned model file in its own
  // private storage. This page talks to it through a hidden frame; each
  // worker that wants it gets a MessagePort of its own, so bytes move
  // frame-to-worker without crossing the page. Ports handed out stay in
  // `modelsPorts` so the off switch can still reach their owners.
  var MODELS_ORIGIN = 'https://models.dutiva.ca';
  var modelsFrame = null;
  var modelsReady = null;
  var modelsSeq = 0;
  var modelsCalls = new Map();
  var modelsPorts = new Set();

  /** The switch, kept in this origin's own storage; on unless set off. */
  function modelsOn() {
    try {
      return localStorage.getItem('dutiva_models_sharing') !== '0';
    } catch (e) {
      return true;
    }
  }

  /** Where the frame is (a local deploy may be named in storage). */
  function modelsOrigin() {
    try {
      var o = localStorage.getItem('dutiva_models_origin');
      if (o && /^https?:\/\/[a-z0-9.-]+(:\d+)?$/.test(o)) return o;
    } catch (e) {
      // The default.
    }
    return MODELS_ORIGIN;
  }

  function onModelsMessage(event) {
    if (!modelsFrame || event.source !== modelsFrame.contentWindow) return;
    if (event.origin !== modelsOrigin()) return;
    var m = event.data || {};
    var done = modelsCalls.get(m.id);
    if (done) {
      modelsCalls.delete(m.id);
      done(m);
    }
  }

  /** The deployed host answers the clean URL with the frame's isolation
   * headers; a laptop's static test server still needs the file's own name. */
  function modelsFramePath() {
    try {
      var host = new URL(modelsOrigin()).hostname;
      if (host === 'localhost' || host === '127.0.0.1' || host.endsWith('.localhost')) {
        return '/frame.html';
      }
    } catch (e) {
      // The deployed default below.
    }
    return '/frame';
  }

  /** The frame answered `hello`: messages may be sent to it. */
  function modelsFrameUp() {
    if (!modelsReady) {
      modelsReady = new Promise(function (resolve) {
        window.addEventListener('message', onModelsMessage);
        modelsFrame = document.createElement('iframe');
        modelsFrame.style.display = 'none';
        modelsFrame.setAttribute('aria-hidden', 'true');
        modelsFrame.tabIndex = -1;
        modelsFrame.src = modelsOrigin() + modelsFramePath();
        (document.body || document.documentElement).appendChild(modelsFrame);
        var tries = 0;
        (function hello() {
          var id = ++modelsSeq;
          modelsCalls.set(id, function (m) {
            resolve(m && m.ok === true);
          });
          modelsFrame.contentWindow.postMessage({ id: id, type: 'hello' }, modelsOrigin());
          setTimeout(function () {
            if (modelsCalls.delete(id)) {
              if (++tries < 10) hello();
              else resolve(false);
            }
          }, 500);
        })();
      });
      modelsReady.then(function (ok) {
        if (!ok) {
          modelsReady = null;
          if (modelsFrame) modelsFrame.remove();
          modelsFrame = null;
        }
      });
    }
    return modelsReady;
  }

  /** A request to the frame over the window; null when it won't answer. */
  function modelsAsk(msg) {
    if (!modelsOn()) return Promise.resolve(null);
    return modelsFrameUp().then(function (ok) {
      if (!ok) return null;
      var id = ++modelsSeq;
      return new Promise(function (resolve) {
        modelsCalls.set(id, resolve);
        var request = Object.assign({ id: id }, msg);
        modelsFrame.contentWindow.postMessage(
          request,
          modelsOrigin(),
          msg.stream ? [msg.stream] : [],
        );
        setTimeout(function () {
          if (modelsCalls.delete(id)) resolve(null);
        }, 120000);
      });
    });
  }

  /** A MessagePort for a worker to own; null while sharing is off. */
  function modelsPort() {
    if (!modelsOn()) return Promise.resolve(null);
    return modelsFrameUp().then(function (ok) {
      if (!ok) return null;
      var channel = new MessageChannel();
      modelsPorts.add(channel.port2);
      modelsFrame.contentWindow.postMessage({ type: 'connect' }, modelsOrigin(), [channel.port1]);
      return channel.port2;
    });
  }

  function modelsSet(on) {
    try {
      localStorage.setItem('dutiva_models_sharing', on ? '1' : '0');
    } catch (e) {
      // Kept in memory for this page only.
    }
    if (!on) {
      for (var p of modelsPorts) {
        try {
          p.postMessage({ type: 'off' });
        } catch (e) {
          // Its worker is gone.
        }
      }
      modelsPorts.clear();
      if (modelsFrame) modelsFrame.remove();
      modelsFrame = null;
      modelsReady = null;
    }
  }

  self.dutivaModels = { on: modelsOn, set: modelsSet, ask: modelsAsk, port: modelsPort };

  // ── Blink: memory retrieval's embedding model (ADR-0030) ───────────
  //
  // Two public pinned files. A copy lives in this origin's OPFS so it is
  // available even when sharing is off; when sharing is on the verified
  // file is offered to models.dutiva.ca, and a peer app's copy is taken
  // from there without a second download. Every load is hashed here too.

  var BLINK = [
    {
      kind: 'tokenizer',
      sha: 'ef35c27d219591f17dede1e0c14f4c5b9ccf5240faad4b1bb24bcbf51470b97d',
      size: 11647800,
      url: 'https://huggingface.co/minishlab/blink-multilingual-64M-int8/resolve/be9afd08023ccaee679d5a8039c05dc16e3c6d38/tokenizer.json',
    },
    {
      kind: 'weights',
      sha: '728507cfe6788644c6186c18d883c3804468cd14fa317d938a596c12b34df88d',
      size: 64000088,
      url: 'https://huggingface.co/minishlab/blink-multilingual-64M-int8/resolve/be9afd08023ccaee679d5a8039c05dc16e3c6d38/model.safetensors',
    },
  ];
  var BLINK_TOTAL = BLINK.reduce(function (n, p) { return n + p.size; }, 0);
  var blinkListeners = new Set();

  function blinkTell(state) {
    blinkListeners.forEach(function (f) { f(Object.assign({}, state)); });
  }

  async function blinkDir(create) {
    var root = await navigator.storage.getDirectory();
    return root.getDirectoryHandle('blink-embedding', { create: create });
  }

  async function blinkHandle(pin, create) {
    try {
      return await (await blinkDir(create)).getFileHandle(pin.sha, { create: create });
    } catch (e) {
      return null;
    }
  }

  function hex(buffer) {
    return Array.from(new Uint8Array(buffer), function (x) { return x.toString(16).padStart(2, '0'); }).join('');
  }

  async function sha256Bytes(bytes) {
    return hex(await crypto.subtle.digest('SHA-256', bytes));
  }

  async function blinkWriteMark(pin, f) {
    var h = await blinkHandle({ sha: pin.sha + '.mark', size: 0 }, true);
    var w = await h.createWritable();
    await w.write(JSON.stringify({ size: f.size, mtime: f.lastModified }));
    await w.close();
  }

  async function blinkLocal(pin, needBytes) {
    var h = await blinkHandle(pin, false);
    if (!h) return null;
    var f = await h.getFile();
    if (f.size !== pin.size) return null;
    var marked = false;
    var mh = await blinkHandle({ sha: pin.sha + '.mark', size: 0 }, false);
    if (mh) {
      try {
        var mark = JSON.parse(await (await mh.getFile()).text());
        marked = mark.size === f.size && mark.mtime === f.lastModified;
      } catch (e) {
        marked = false;
      }
    }
    var bytes = marked && needBytes === false ? null : await f.arrayBuffer();
    if (!marked) {
      if ((await sha256Bytes(bytes)) !== pin.sha) {
        try { await (await blinkDir(false)).removeEntry(pin.sha); } catch (e) { /* gone */ }
        return null;
      }
      await blinkWriteMark(pin, f);
    }
    return needBytes === false ? true : bytes;
  }

  async function blinkShared(pin) {
    if (!modelsOn()) return null;
    var wanted = await modelsAsk({ type: 'want', sha: pin.sha });
    if (!wanted || !wanted.ok) return null;
    var sent = await modelsAsk({ type: 'send', sha: pin.sha, from: 0 });
    if (!sent || !sent.ok || !sent.stream) return null;
    var bytes = await new Response(sent.stream).arrayBuffer();
    if (bytes.byteLength !== pin.size || (await sha256Bytes(bytes)) !== pin.sha) return null;
    await modelsAsk({ type: 'use', sha: pin.sha });
    return bytes;
  }

  async function blinkOne(pin) {
    return (await blinkLocal(pin)) || (await blinkShared(pin));
  }

  function blinkStateObject(state, done, why) {
    return { state: state, done: done, total: BLINK_TOTAL, why: why || null };
  }

  async function blinkState() {
    for (var pin of BLINK) {
      var local = !!(await blinkLocal(pin, false));
      var shared = false;
      if (!local && modelsOn()) {
        var wanted = await modelsAsk({ type: 'want', sha: pin.sha });
        shared = !!(wanted && wanted.ok);
      }
      if (!local && !shared) return blinkStateObject('absent', 0);
    }
    return blinkStateObject('ready', BLINK_TOTAL);
  }

  function concatChunks(chunks, size) {
    var out = new Uint8Array(size);
    var at = 0;
    for (var chunk of chunks) {
      out.set(chunk, at);
      at += chunk.length;
    }
    return out.buffer;
  }

  async function downloadBlink() {
    var done = 0;
    try {
      for (var pin of BLINK) {
        if (await blinkOne(pin)) {
          done += pin.size;
          blinkTell(blinkStateObject('downloading', done));
          continue;
        }
        var response = await fetch(pin.url);
        if (!response.ok || !response.body) throw new Error('download_' + response.status);
        var reader = response.body.getReader();
        var chunks = [];
        var got = 0;
        for (;;) {
          var next = await reader.read();
          if (next.done) break;
          chunks.push(next.value);
          got += next.value.length;
          blinkTell(blinkStateObject('downloading', done + got));
        }
        if (got !== pin.size) throw new Error('download_short');
        blinkTell(blinkStateObject('checking', done + got));
        var bytes = concatChunks(chunks, got);
        if ((await sha256Bytes(bytes)) !== pin.sha) throw new Error('checksum');
        var h = await blinkHandle(pin, true);
        var w = await h.createWritable();
        await w.write(bytes);
        await w.close();
        var f = await h.getFile();
        await blinkWriteMark(pin, f);
        if (modelsOn()) {
          await modelsAsk({ type: 'give', sha: pin.sha, size: pin.size, stream: f.stream() });
        }
        done += pin.size;
      }
      var ready = blinkStateObject('ready', BLINK_TOTAL);
      blinkTell(ready);
      return ready;
    } catch (e) {
      var failed = blinkStateObject('failed', 0, e && e.message ? e.message : 'download');
      blinkTell(failed);
      return failed;
    }
  }

  async function blinkBytes() {
    var tokenizer = await blinkOne(BLINK[0]);
    var weights = await blinkOne(BLINK[1]);
    if (!tokenizer || !weights) return null;
    return { tokenizer: tokenizer, weights: weights };
  }

  async function removeBlink() {
    try {
      var d = await blinkDir(false);
      for (var pin of BLINK) {
        try { await d.removeEntry(pin.sha); } catch (e) { /* gone */ }
        try { await d.removeEntry(pin.sha + '.mark'); } catch (e) { /* gone */ }
        await modelsAsk({ type: 'unuse', sha: pin.sha });
      }
    } catch (e) {
      // Nothing to remove.
    }
    var absent = blinkStateObject('absent', 0);
    blinkTell(absent);
    return absent;
  }

  function onBlinkUpdate(f) {
    blinkListeners.add(f);
  }

  // ── Gemma: the worker (mind/worker.js) ────────────────────────────

  var worker = null;
  var next = 0;
  var waiting = new Map();
  var pieces = new Map();
  var listeners = new Set();

  function gemma() {
    if (!worker) {
      worker = new Worker('mind/worker.js', { name: 'gemma' });
      worker.onmessage = function (event) {
        var m = event.data || {};
        if (m.type === 'update') {
          listeners.forEach(function (f) { f(m.state); });
          return;
        }
        if (m.type === 'piece') {
          var on = pieces.get(m.id);
          if (on) on(m.text);
          return;
        }
        var done = waiting.get(m.id);
        waiting.delete(m.id);
        pieces.delete(m.id);
        if (done) done(m.result);
      };
      worker.onerror = function () {
        // A worker that can't start answers nothing: every call waiting
        // hears that, and the next call starts a fresh one.
        waiting.forEach(function (done) { done(null); });
        waiting.clear();
        pieces.clear();
        worker = null;
      };
      // The shared store (ADR-0030): its own port to the frame.
      modelsPort().then(function (p) {
        worker.postMessage({ type: 'store', port: p }, p ? [p] : []);
      });
    }
    return worker;
  }

  function ask(type, extra, onPiece) {
    var id = ++next;
    var answer = new Promise(function (resolve) {
      waiting.set(id, resolve);
      if (onPiece) pieces.set(id, onPiece);
      gemma().postMessage(Object.assign({}, extra, { type: type, id: id }));
    });
    return { id: id, answer: answer };
  }

  var unsupported = { state: 'unsupported', why: 'webgpu', done: 0, total: 0 };

  function gemmaSupported() {
    return !!(typeof Worker !== 'undefined' && navigator.gpu && navigator.storage && navigator.storage.getDirectory);
  }

  /** Gemma's state: `unsupported`, `absent`, `downloading`, `checking`, `failed` or `ready`. */
  async function gemmaState() {
    if (!gemmaSupported()) return Object.assign({}, unsupported, { sharing: modelsOn() });
    var s = (await ask('state').answer) || unsupported;
    return Object.assign({}, s, { sharing: modelsOn() });
  }

  /**
   * Starts the download into this site's private storage; resolves with
   * its state at once (its progress comes to `onGemmaUpdate`). [url]:
   * where the file comes from (Hugging Face, or the app's mirror).
   * [token]: the person's own Hugging Face token, sent only to Hugging
   * Face.
   */
  async function downloadGemma(url, token) {
    if (!gemmaSupported()) return unsupported;
    return (await ask('download', { url: url, token: token || null }).answer) || unsupported;
  }

  async function removeGemma() {
    if (!gemmaSupported()) return unsupported;
    return (await ask('remove').answer) || unsupported;
  }

  function onGemmaUpdate(f) {
    listeners.add(f);
  }

  /** The person's shared-store switch (ADR-0030), on by default. */
  async function modelsSharing() {
    return modelsOn();
  }

  async function setModelsSharing(on) {
    modelsSet(on);
    if (worker) {
      if (on) {
        modelsPort().then(function (p) {
          if (p) worker.postMessage({ type: 'store', port: p }, [p]);
        });
      } else {
        worker.postMessage({ type: 'store', port: null });
      }
    }
    return gemmaState();
  }

  /**
   * Gemma's reply to a turn, piece by piece (the worker applies the
   * model's own chat format). [lines]: the turn as JSON, `system` first,
   * the person's words last. Returns {done, cancel} as `streamBuiltIn`.
   */
  function streamGemma(lines, temperature, onPiece) {
    var call = ask('stream', { body: JSON.stringify({ messages: JSON.parse(lines), temperature: temperature }) }, onPiece);
    var done = call.answer.then(function (r) {
      if (!r) throw new Error('cant_start');
      if (r.status !== 200) throw new Error(JSON.parse(r.body).error || 'model');
    });
    return {
      done: done,
      cancel: function () {
        if (worker) worker.postMessage({ type: 'cancel', id: call.id });
      },
    };
  }

  /**
   * Readies whichever model answers here before the first turn: Chrome's
   * own (a session made and dropped loads it), else Gemma when its file
   * is here. Resolves with `builtIn`, `gemma` or null; never throws.
   */
  async function warmUp() {
    try {
      if ((await builtInStatus()) === 'available') {
        var s = await builtIn().create(langOptions('en'));
        s.destroy();
        return 'builtIn';
      }
    } catch (e) {
      // Gemma, then.
    }
    if (!gemmaSupported()) return null;
    try {
      var r = await ask('warm').answer;
      return r && r.warm ? 'gemma' : null;
    } catch (e) {
      return null;
    }
  }

  self.dutivaDeviceAi = {
    warmUp: warmUp,
    builtInStatus: builtInStatus,
    prepareBuiltIn: prepareBuiltIn,
    streamBuiltIn: streamBuiltIn,
    gemmaSupported: gemmaSupported,
    gemmaState: gemmaState,
    downloadGemma: downloadGemma,
    removeGemma: removeGemma,
    onGemmaUpdate: onGemmaUpdate,
    streamGemma: streamGemma,
    modelsSharing: modelsSharing,
    setModelsSharing: setModelsSharing,
    blinkState: blinkState,
    downloadBlink: downloadBlink,
    blinkBytes: blinkBytes,
    removeBlink: removeBlink,
    onBlinkUpdate: onBlinkUpdate,
  };
})();
