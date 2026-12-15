const controllers = new Map();
const cancelledTokens = new Set();
// Keep the worker's boundary independently bounded; the Rust caller uses
// these same ceilings, but message fields cannot enlarge them.
const MAX_HEADER_BYTES = 32 * 1024;
const MAX_BODY_BYTES = 64 * 1024 * 1024;
const MAX_REQUEST_BYTES = 64 * 1024 * 1024;
const boundedInt = (value, max) => Number.isSafeInteger(value) && value > 0 && value <= max;
const cancelBroadcast = typeof BroadcastChannel === 'function'
  ? new BroadcastChannel('dutiva-own-transport-cancel')
  : null;
if (cancelBroadcast) {
  cancelBroadcast.onmessage = ({data}) => {
    if (typeof data !== 'string' || !data.startsWith('cancel:')) return;
    const token = data.slice(7);
    cancelledTokens.add(token);
    if (cancelledTokens.size > 256) cancelledTokens.delete(cancelledTokens.values().next().value);
    for (const active of controllers.values()) {
      if (active.cancelToken === token) active.controller.abort();
    }
  };
}

self.onmessage = async ({data}) => {
  if (data && data.cancel) {
    controllers.get(Number(data.cancel))?.controller.abort();
    return;
  }

  // With no valid shared control block there is nowhere safe to signal a
  // failure. Ignore that message without damaging other active requests.
  if (!data || !(data.control instanceof SharedArrayBuffer) || data.control.byteLength !== 48) return;
  const control = new Int32Array(data.control);
  const progress = () => {
    Atomics.add(control, 8, 1);
    Atomics.notify(control, 8);
  };
  const requestId = Number(data.requestId) || 0;
  Atomics.store(control, 6, requestId >>> 0);
  Atomics.store(control, 7, Math.floor(requestId / 4294967296));

  const fail = (status, reason) => {
    Atomics.store(control, 1, status);
    Atomics.store(control, 4, 1);
    Atomics.store(control, 5, reason);
    Atomics.store(control, 0, 3);
    progress();
  };

  try {
    if (!(data.out instanceof SharedArrayBuffer) ||
        data.outSize !== data.out.byteLength ||
        !boundedInt(data.headerLimit, MAX_HEADER_BYTES) ||
        !boundedInt(data.limit, MAX_BODY_BYTES) ||
        data.headerLimit + data.limit > data.outSize ||
        !boundedInt(data.requestLimit, MAX_REQUEST_BYTES) ||
        (data.body != null && (!(data.body instanceof Uint8Array) ||
          data.body.byteLength > data.requestLimit)) ||
        (data.cancelToken != null &&
          (typeof data.cancelToken !== 'string' ||
           !/^[A-Za-z0-9_-]{1,128}$/.test(data.cancelToken))) ||
        controllers.has(requestId) ||
        (data.cancelToken != null && cancelledTokens.has(data.cancelToken)) ||
        (data.cancelToken != null && Array.from(controllers.values())
          .some((active) => active.cancelToken === data.cancelToken))) {
      fail(0, 1);
      return;
    }
    const out = new Uint8Array(data.out);
    const endpoint = new URL(data.url);
    const headerNames = Object.keys(data.headers || {});
    // Model and speech endpoints carry no query. Library's S3 `request`
    // kind does: listing is itself a signed query (`list-type`, `prefix`,
    // a continuation token), so rejecting every search part made browser
    // `own` storage impossible before its first sync.
    const validEndpoint = ['http:', 'https:'].includes(endpoint.protocol) &&
        endpoint.username === '' && endpoint.password === '' &&
        (data.kind === 'request' || endpoint.search === '') && endpoint.hash === '';
    const validMethod = ['GET', 'POST', 'PATCH', 'DELETE', 'PUT'].includes(data.method);
    const validHeaders = headerNames.every((name) =>
      ['authorization', 'apikey', 'content-type', 'accept', 'range',
       'x-amz-date', 'x-amz-content-sha256'].includes(name) &&
      String(data.headers[name]).length <= 8192);
    if (!validEndpoint || !validMethod || !validHeaders ||
        !Number.isSafeInteger(data.requestId) || data.requestId < 1 ||
        !Number.isSafeInteger(data.timeout) ||
        data.timeout < 1 || data.timeout > 180000) {
      fail(0, 1);
      return;
    }

    const controller = new AbortController();
    controllers.set(requestId, {controller, cancelToken: data.cancelToken || null});
    const timer = setTimeout(() => controller.abort(), data.timeout);
    let completed = false;
    try {
      const response = await fetch(data.url, {
        method: data.method,
        headers: data.headers,
        body: data.body || undefined,
        redirect: 'error',
        credentials: 'omit',
        cache: 'no-store',
        referrerPolicy: 'no-referrer',
        signal: controller.signal,
      });
      if (response.type === 'opaqueredirect') {
        fail(302, 2);
        return;
      }
      if (response.status >= 300 && response.status < 400) {
        fail(response.status, 2);
        return;
      }

      const headerText = JSON.stringify(Array.from(response.headers.entries()));
      const headerBytes = new TextEncoder().encode(headerText);
      if (headerBytes.byteLength > data.headerLimit) {
        fail(0, 4);
        return;
      }
      out.set(headerBytes, 0);
      Atomics.store(control, 1, response.status);
      Atomics.store(control, 3, headerBytes.byteLength);
      Atomics.store(control, 0, 2);
      progress();

      let size = 0;
      const reader = response.body && response.body.getReader();
      if (reader) {
        for (;;) {
          const piece = await reader.read();
          if (piece.done) break;
          size += piece.value.byteLength;
          if (size > data.limit) {
            controller.abort();
            fail(0, 3);
            return;
          }
          out.set(piece.value, data.headerLimit + size - piece.value.byteLength);
          Atomics.store(control, 2, size);
          progress();
        }
      }
      completed = true;
      Atomics.store(control, 0, 3);
      progress();
    } finally {
      // A rejected response may still be downloading (for example when its
      // headers exceed the cap). Release the network body on every early exit.
      if (!completed) controller.abort();
      clearTimeout(timer);
      controllers.delete(requestId);
    }
  } catch (_) {
    fail(0, 2);
  }
};

postMessage('ready');
