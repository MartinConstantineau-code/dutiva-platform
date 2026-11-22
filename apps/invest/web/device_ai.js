// A model in this browser for Tally (ADR-0015; the dutiva_device_ai
// package's web side calls `self.dutivaDeviceAi`).
//
// - Built in: Chrome's own model (the Prompt API, `LanguageModel`), on a
//   desktop Chrome that has it. Chrome fetches it the first time.
// - Gemma: a web `.litertlm` file, downloaded once into this site's Cache
//   Storage (`dutiva-gemma`) and run by MediaPipe on WebGPU. Its runtime
//   (genai/vendor/, fetched by tool/fetch_web_genai.sh) loads only when
//   Gemma is asked for. The file streams in and is cut into 64 MB pieces,
//   each kept as it fills under its own key (a query, which the cache keeps
//   apart; it ignores a fragment): a dropped connection resumes from the
//   first missing piece, nothing holds the whole file in memory, and the
//   pieces are read back as one stream.
//
// Nothing here holds a rule: the app's core builds every turn.
(function () {
  'use strict';

  var CACHE = 'dutiva-gemma';
  var PIECE = 64 * 1024 * 1024;

  function pieceKey(url, i) {
    return url + '?dutiva-piece=' + i;
  }
  function doneKey(url) {
    return url + '?dutiva-whole';
  }
  var llm = null;
  var llmUrl = null;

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

  function gemmaSupported() {
    return !!(navigator.gpu && self.caches);
  }

  async function gemmaReady(url) {
    if (!self.caches) return false;
    var c = await caches.open(CACHE);
    return !!(await c.match(doneKey(url)));
  }

  /**
   * Downloads the model into the cache, reporting progress (0 to 1): one
   * streamed request, cut into 64 MB pieces kept as each fills; after a
   * dropped connection it asks again from the first missing piece (an HTTP
   * range). [token]: the member's own Hugging Face token, sent only to
   * Hugging Face.
   */
  async function downloadGemma(url, token, total, onProgress) {
    var c = await caches.open(CACHE);
    var count = Math.ceil(total / PIECE);
    var next = 0;
    while (next < count && (await c.match(pieceKey(url, next)))) next++;
    onProgress((next * PIECE) / total);
    var failures = 0;
    while (next < count) {
      var headers = {};
      if (token && new URL(url).host === 'huggingface.co') headers.Authorization = 'Bearer ' + token;
      if (next > 0) headers.Range = 'bytes=' + next * PIECE + '-';
      try {
        var resp = await fetch(url, { headers: headers });
        if (resp.status === 401 || resp.status === 403) throw new Error('needs_access');
        if (!(resp.status === 200 && next === 0) && resp.status !== 206) {
          throw new Error('http_' + resp.status);
        }
        var reader = resp.body.getReader();
        var buf = new Uint8Array(Math.min(PIECE, total - next * PIECE));
        var fill = 0;
        for (;;) {
          var r = await reader.read();
          if (r.done) break;
          var chunk = r.value;
          var at = 0;
          while (at < chunk.length) {
            var take = Math.min(chunk.length - at, buf.length - fill);
            buf.set(chunk.subarray(at, at + take), fill);
            fill += take;
            at += take;
            if (fill === buf.length) {
              await c.put(pieceKey(url, next), new Response(buf));
              next++;
              failures = 0;
              onProgress(Math.min(1, (next * PIECE) / total));
              if (next >= count) break;
              buf = new Uint8Array(Math.min(PIECE, total - next * PIECE));
              fill = 0;
            }
          }
          if (next >= count) break;
          onProgress(Math.min(1, (next * PIECE + fill) / total));
        }
        if (next < count) throw new Error('short_download');
      } catch (e) {
        if (String(e).indexOf('needs_access') >= 0 || ++failures > 5) throw e;
        await new Promise(function (r) { setTimeout(r, 1000 * failures); });
      }
    }
    await c.put(doneKey(url), new Response(JSON.stringify({ total: total, pieces: count })));
  }

  /** The kept pieces, read back in order as one stream. */
  async function wholeStream(url) {
    var c = await caches.open(CACHE);
    var done = await c.match(doneKey(url));
    if (!done) throw new Error('not_downloaded');
    var count = (await done.json()).pieces;
    var i = 0;
    var reader = null;
    return new ReadableStream({
      pull: async function (ctl) {
        for (;;) {
          if (!reader) {
            if (i >= count) {
              ctl.close();
              return;
            }
            var piece = await c.match(pieceKey(url, i++));
            if (!piece) throw new Error('piece_missing');
            reader = piece.body.getReader();
          }
          var r = await reader.read();
          if (r.done) {
            reader = null;
            continue;
          }
          ctl.enqueue(r.value);
          return;
        }
      },
    });
  }

  async function removeGemma(url) {
    if (llm) {
      llm.close();
      llm = null;
      llmUrl = null;
    }
    if (!self.caches) return;
    var c = await caches.open(CACHE);
    var keys = await c.keys();
    for (var k of keys) {
      if (k.url.indexOf(url) === 0) await c.delete(k);
    }
  }

  async function engine(url) {
    if (llm && llmUrl === url) return llm;
    if (llm) llm.close();
    var mp = await import(new URL('genai/vendor/genai_bundle.mjs', document.baseURI).href);
    var files = await mp.FilesetResolver.forGenAiTasks(
      new URL('genai/vendor/wasm', document.baseURI).href,
    );
    var stream = await wholeStream(url);
    llm = await mp.LlmInference.createFromOptions(files, {
      baseOptions: { modelAssetBuffer: stream.getReader() },
      maxTokens: 4096,
    });
    llmUrl = url;
    return llm;
  }

  async function askGemma(url, prompt) {
    return (await engine(url)).generateResponse(prompt);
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
