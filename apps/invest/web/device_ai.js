// A model in this browser for Tally (ADR-0015; the dutiva_device_ai
// package's web side calls `self.dutivaDeviceAi`).
//
// - Built in: Chrome's own model (the Prompt API, `LanguageModel`), on a
//   desktop Chrome that has it. Chrome fetches it the first time.
// - Gemma: Gemma 4 E2B's web build, run by Google's LiteRT-LM on WebGPU in
//   a worker shared with Wellness (mind/worker.js, installed with its
//   runtime by tool/fetch_web_gemma.sh): downloaded once into this site's
//   private storage, resumed where it stopped, checked by SHA-256. The
//   worker starts only when Gemma is asked about. The first build's file
//   (MediaPipe's, in Cache Storage `dutiva-gemma`) is dropped when Gemma
//   is downloaded again or removed.
//
// Nothing here holds a rule: the app's core builds every turn.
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

  async function askBuiltIn(system, prompt, lang) {
    var lm = builtIn();
    if (!lm) throw new Error('unavailable');
    var opts = langOptions(lang);
    opts.initialPrompts = [{ role: 'system', content: system }];
    var s = await lm.create(opts);
    try {
      return await s.prompt(prompt);
    } finally {
      s.destroy();
    }
  }

  // ── Gemma: the shared worker (mind/worker.js) ─────────────────────

  var worker = null;
  var next = 0;
  var waiting = new Map();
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
        var done = waiting.get(m.id);
        waiting.delete(m.id);
        if (done) done(m.result);
      };
      worker.onerror = function () {
        waiting.forEach(function (done) { done(null); });
        waiting.clear();
        worker = null;
      };
    }
    return worker;
  }

  function ask(type, extra) {
    return new Promise(function (resolve) {
      var id = ++next;
      waiting.set(id, resolve);
      gemma().postMessage(Object.assign({}, extra, { type: type, id: id }));
    });
  }

  /** The first build's file (MediaPipe's, in Cache Storage): never read again. */
  async function dropOldFile() {
    try {
      if (self.caches) await caches.delete('dutiva-gemma');
    } catch (e) {
      // Nothing kept.
    }
  }

  function gemmaSupported() {
    return !!(navigator.gpu && navigator.storage && navigator.storage.getDirectory);
  }

  async function gemmaReady() {
    var s = await ask('state');
    return !!s && s.state === 'ready';
  }

  /**
   * Downloads the model into this site's private storage, reporting
   * progress (0 to 1); resolves once it passed its check. [url]: where the
   * file comes from (Hugging Face, or the app's mirror). [token]: the
   * member's own Hugging Face token, sent only to Hugging Face.
   */
  async function downloadGemma(url, token, total, onProgress) {
    await dropOldFile();
    return new Promise(function (resolve, reject) {
      function moved(s) {
        if (!s) return reject(new Error('cant_start'));
        if (s.state === 'ready') {
          listeners.delete(moved);
          onProgress(1);
          resolve();
        } else if (s.state === 'failed' || s.state === 'unsupported' || s.state === 'absent') {
          // `absent`: removed while it downloaded.
          listeners.delete(moved);
          reject(new Error(s.why || (s.state === 'absent' ? 'cancelled' : s.state)));
        } else if (s.total > 0) {
          onProgress(Math.min(1, s.done / s.total));
        }
      }
      listeners.add(moved);
      ask('download', { url: url, token: token || null }).then(moved);
    });
  }

  async function removeGemma() {
    await dropOldFile();
    await ask('remove');
  }

  /** Gemma's reply: the worker applies the model's own chat format. */
  async function askGemma(url, system, prompt) {
    var r = await ask('chat', {
      body: JSON.stringify({
        messages: [
          { role: 'system', content: system },
          { role: 'user', content: prompt },
        ],
      }),
    });
    if (!r || r.status !== 200) throw new Error(r ? JSON.parse(r.body).error || 'model' : 'cant_start');
    return JSON.parse(r.body).choices[0].message.content;
  }

  self.dutivaDeviceAi = {
    builtInStatus: builtInStatus,
    prepareBuiltIn: prepareBuiltIn,
    askBuiltIn: askBuiltIn,
    gemmaSupported: gemmaSupported,
    gemmaReady: gemmaReady,
    downloadGemma: downloadGemma,
    removeGemma: removeGemma,
    askGemma: askGemma,
  };
})();
