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

  /**
   * Chrome's model's reply to one prompt, piece by piece: each piece to
   * `onPiece` as it comes. Returns {done, cancel}: `done` settles when the
   * reply is whole (or fails); `cancel` stops it there.
   */
  function streamBuiltIn(system, prompt, lang, onPiece) {
    var abort = new AbortController();
    var done = (async function () {
      var lm = builtIn();
      if (!lm) throw new Error('unavailable');
      var opts = langOptions(lang);
      opts.initialPrompts = [{ role: 'system', content: system }];
      opts.signal = abort.signal;
      var s = await lm.create(opts);
      try {
        var stream = s.promptStreaming(prompt, { signal: abort.signal });
        for await (var piece of stream) {
          if (piece) onPiece(String(piece));
        }
      } catch (e) {
        if (!abort.signal.aborted) throw e;
      } finally {
        s.destroy();
      }
    })();
    return { done: done, cancel: function () { abort.abort(); } };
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
    if (!gemmaSupported()) return unsupported;
    return (await ask('state').answer) || unsupported;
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

  self.dutivaDeviceAi = {
    builtInStatus: builtInStatus,
    prepareBuiltIn: prepareBuiltIn,
    streamBuiltIn: streamBuiltIn,
    gemmaSupported: gemmaSupported,
    gemmaState: gemmaState,
    downloadGemma: downloadGemma,
    removeGemma: removeGemma,
    onGemmaUpdate: onGemmaUpdate,
    streamGemma: streamGemma,
  };
})();
