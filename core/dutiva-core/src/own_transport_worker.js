self.onmessage = async ({data}) => {
  const control = new Int32Array(data.control);
  const out = new Uint8Array(data.out);
  const finish = (status, failed, headerBytes, bodyBytes, reason = 0) => {
    const requestId = Number(data.requestId) || 0;
    Atomics.store(control, 6, requestId >>> 0);
    Atomics.store(control, 7, Math.floor(requestId / 4294967296));
    Atomics.store(control, 1, status);
    Atomics.store(control, 2, bodyBytes);
    Atomics.store(control, 3, headerBytes);
    Atomics.store(control, 4, failed);
    Atomics.store(control, 5, reason);
    Atomics.store(control, 0, 1);
    Atomics.notify(control, 0);
  };
  try {
    const endpoint = new URL(data.url);
    const headerNames = Object.keys(data.headers || {});
    const validEndpoint = ['http:', 'https:'].includes(endpoint.protocol) &&
        endpoint.username === '' && endpoint.password === '' &&
        endpoint.search === '' && endpoint.hash === '';
    const validMethod = ['GET', 'POST', 'PATCH', 'DELETE', 'PUT'].includes(data.method);
    const validHeaders = headerNames.every((name) =>
      ['authorization', 'content-type', 'accept'].includes(name) &&
      String(data.headers[name]).length <= 8192);
    if (!validEndpoint || !validMethod || !validHeaders ||
        !Number.isSafeInteger(data.requestId) || data.requestId < 1 ||
        !Number.isSafeInteger(data.limit) || data.limit < 1 ||
        data.limit > data.outSize || !Number.isSafeInteger(data.timeout) ||
        data.timeout < 1 || data.timeout > 180000 ||
        (data.body && data.body.byteLength > data.requestLimit)) {
      finish(0, 1, 0, 0, 1);
      return;
    }
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), data.timeout);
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
        finish(302, 1, 0, 0, 2);
        return;
      }
      if (response.status >= 300 && response.status < 400) {
        finish(response.status, 1, 0, 0, 2);
        return;
      }
      const chunks = [];
      let size = 0;
      const reader = response.body && response.body.getReader();
      if (reader) {
        for (;;) {
          const piece = await reader.read();
          if (piece.done) break;
          size += piece.value.byteLength;
          if (size > data.limit) {
            controller.abort();
            finish(0, 1, 0, 0, 3);
            return;
          }
          chunks.push(piece.value);
        }
      }
      const headerText = JSON.stringify(Array.from(response.headers.entries()));
      const headerBytes = new TextEncoder().encode(headerText);
      if (headerBytes.byteLength > data.headerLimit) {
        finish(0, 1, 0, 0, 4);
        return;
      }
      out.set(headerBytes, 0);
      let offset = data.headerLimit;
      for (const chunk of chunks) {
        out.set(chunk, offset);
        offset += chunk.byteLength;
      }
      finish(response.status, 0, headerBytes.byteLength, size);
    } finally {
      clearTimeout(timer);
    }
  } catch (_) {
    finish(0, 1, 0, 0, 2);
  }
};

postMessage('ready');
