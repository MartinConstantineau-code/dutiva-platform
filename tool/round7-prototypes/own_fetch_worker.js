// Prototype only: independent browser worker, not wired to product Wasm.
// Caller must validate the configured endpoint and route before dispatch.
self.onmessage = async ({data}) => {
  const {id, url, method, headers, body, limit = 65536, timeout = 3000} = data;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), Math.min(timeout, 10000));
  try {
    if (!Number.isSafeInteger(limit) || limit < 1 || limit > 1048576) throw Error('invalid_limit');
    const response = await fetch(url, {method, headers, body, redirect: 'error',
      credentials: 'omit', cache: 'no-store', referrerPolicy: 'no-referrer', signal: controller.signal});
    const chunks = []; let size = 0;
    const reader = response.body?.getReader();
    if (reader) {
      for (;;) {
        const {done, value} = await reader.read();
        if (done) break;
        size += value.byteLength;
        if (size > limit) { controller.abort(); throw Error('response_limit'); }
        chunks.push(value);
      }
    }
    const bytes = new Uint8Array(size); let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
    self.postMessage({id, ok: true, status: response.status, body: bytes.buffer}, [bytes.buffer]);
  } catch (_) {
    self.postMessage({id, ok: false, error: 'transport_refused'});
  } finally { clearTimeout(timer); }
};
