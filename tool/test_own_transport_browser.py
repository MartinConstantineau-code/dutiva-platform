"""Browser execution checks for the exact embedded own-endpoint transport worker.

Loopback-only synthetic fixtures. The browser never needs a real provider,
member content or credentials. Run with `--browser chromium`, `--browser webkit`
or `--browser firefox`.
"""

import argparse
import json
import pathlib
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parents[1]
WORKER = (ROOT / 'core/dutiva-core/src/own_transport_worker.js').read_text()
HEADER_LIMIT = 32 * 1024
RESPONSE_LIMIT = 16 * 1024 * 1024

contacts = []
scheme_port = 0

PAGE = b'''<!doctype html><meta charset="utf-8"><title>synthetic transport fixture</title>'''


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, code, body=b'', **headers):
        self.send_response(code)
        corp = headers.pop('Cross_Origin_Resource_Policy', 'same-origin')
        for key, value in headers.items():
            self.send_header(key.replace('_', '-'), str(value))
        self.send_header('Cross-Origin-Resource-Policy', corp)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_GET(self):
        self.dispatch()

    def do_POST(self):
        self.dispatch()

    def dispatch(self):
        length = int(self.headers.get('Content-Length', 0) or 0)
        body = self.rfile.read(length)
        if self.path == '/':
            self.send(
                200,
                PAGE,
                Content_Type='text/html',
                Cross_Origin_Opener_Policy='same-origin',
                Cross_Origin_Embedder_Policy='require-corp',
            )
        elif self.path == '/worker.js':
            self.send(
                200,
                WORKER.encode(),
                Content_Type='text/javascript',
                Cross_Origin_Resource_Policy='cross-origin',
            )
        elif self.path == '/target':
            contacts.append(('target', self.server.server_port, dict(self.headers), body))
            self.send(200, b'wrong destination', Access_Control_Allow_Origin='*', Cross_Origin_Resource_Policy='cross-origin')
        elif self.path.startswith('/redirect/'):
            _, _, status, mode = self.path.split('/')
            if mode == 'same':
                target = '/target'
            elif mode == 'scheme':
                target = f'https://127.0.0.1:{scheme_port}/target'
            else:
                target = f'http://127.0.0.1:{other.server_port}/target'
            self.send(int(status), Location=target)
        elif self.path == '/direct':
            self.server.seen = {
                'authorization': self.headers.get('Authorization'),
                'apikey': self.headers.get('apikey'),
                'body': body.decode(),
                'cookie': self.headers.get('Cookie'),
                'referer': self.headers.get('Referer'),
            }
            self.send(200, b'ok')
        elif self.path.startswith('/s3'):
            self.server.s3_seen = {
                'authorization': self.headers.get('authorization'),
                'x_amz_date': self.headers.get('x-amz-date'),
                'x_amz_content_sha256': self.headers.get('x-amz-content-sha256'),
                'range': self.headers.get('range'),
                'path': self.path,
            }
            self.send(200, b'abc', Access_Control_Allow_Origin='*')
        elif self.path == '/no-cors':
            self.send(200, b'no cors', Cross_Origin_Resource_Policy='cross-origin')
        elif self.path == '/large':
            self.send(200, b'x' * 2048)
        elif self.path == '/cancel':
            self.send_response(200)
            self.send_header('Content-Type', 'application/octet-stream')
            self.send_header('Cross-Origin-Resource-Policy', 'cross-origin')
            self.end_headers()
            aborted = False
            for n in range(900):
                try:
                    self.wfile.write(bytes([n % 256]) * 16384)
                    self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    aborted = True
                    break
                time.sleep(0.005)
            if aborted:
                self.server.cancel_aborted = True
            else:
                self.server.cancel_completed = True
        elif self.path == '/slow':
            time.sleep(0.3)
            self.send(200, b'late')
        else:
            self.send(404)


def raw_tls_probe_listener():
    global scheme_port
    sock = socket.socket()
    sock.bind(('127.0.0.1', 0))
    scheme_port = sock.getsockname()[1]
    sock.listen()
    sock.settimeout(0.2)
    contacts_seen = {'count': 0, 'bytes': 0}

    def serve():
        while True:
            try:
                conn, _ = sock.accept()
            except socket.timeout:
                continue
            except OSError:
                return
            contacts_seen['count'] += 1
            try:
                contacts_seen['bytes'] += len(conn.recv(4096))
            except OSError:
                pass
            conn.close()

    threading.Thread(target=serve, daemon=True).start()
    return sock, contacts_seen


def evaluate(page, source_port):
    return page.evaluate(
        '''async ({workerUrl, sourceUrl, otherUrl}) => {
  const workerSource = await (await fetch(workerUrl)).text();
  const make = () => {
    const blob = new Blob([workerSource], {type: 'text/javascript'});
    return new Worker(URL.createObjectURL(blob));
  };
  const call = (url, extras={}) => new Promise((resolve) => {
    const controlBuffer = new SharedArrayBuffer(12 * 4);
    const outBuffer = new SharedArrayBuffer((32 + 16 * 1024) * 1024);
    const control = new Int32Array(controlBuffer);
    const body = new TextEncoder().encode('synthetic-only');
    const worker = make();
    const thisRequestId = requestId++;
    const timer = setTimeout(() => {
      worker.terminate();
      resolve({failed: 1, status: 0, body: '', error: 'harness timeout'});
    }, 5000);
    worker.postMessage({
      control: controlBuffer,
      out: outBuffer,
      outSize: outBuffer.byteLength,
      headerLimit: 32 * 1024,
      requestLimit: 16 * 1024 * 1024,
      limit: extras.limit ?? 16 * 1024 * 1024,
      timeout: extras.timeout ?? 1000,
      requestId: thisRequestId,
      url,
      method: extras.method ?? 'POST',
      headers: extras.headers ?? {authorization: 'Bearer fixture-only', apikey: 'anon-fixture-only', 'content-type': 'text/plain'},
      body: extras.body === null ? undefined : (extras.body ?? body),
      kind: extras.kind,
    });
    const poll = () => {
      if (Atomics.load(control, 0) !== 3) {
        setTimeout(poll, 5);
        return;
      }
      clearTimeout(timer);
      const failed = Atomics.load(control, 4);
      const reason = Atomics.load(control, 5);
      const status = Atomics.load(control, 1);
      const bodyLength = Atomics.load(control, 2);
      const bytes = new Uint8Array(outBuffer, 32 * 1024, bodyLength).slice();
      resolve({failed, reason, status, body: new TextDecoder().decode(bytes)});
    };
    poll();
  });
  const results = [];
  let requestId = 1;
  const direct = await call(`${sourceUrl}/direct`);
  results.push(['direct', direct.failed === 0 && direct.status === 200 && direct.body === 'ok', direct]);
  for (const code of [301, 302, 303, 307, 308]) {
    for (const mode of ['same', 'cross', 'scheme']) {
      const redirected = await call(`${sourceUrl}/redirect/${code}/${mode}`);
      results.push([`${code}/${mode}`, redirected.failed === 1, redirected]);
    }
  }
  results.push(['response-limit', (await call(`${sourceUrl}/large`, {limit: 128})).failed === 1]);
  results.push(['timeout', (await call(`${sourceUrl}/slow`, {timeout: 20})).failed === 1]);
  results.push(['query-refused', (await call(`${sourceUrl}/direct?x=1`)).failed === 1]);
  const s3 = await call(`${sourceUrl}/s3?list-type=2&prefix=x`, {
    kind: 'request', method: 'GET', body: null,
    headers: {
      authorization: 'AWS4-HMAC-SHA256 Credential=fixture',
      'x-amz-date': '20261212T000000Z',
      'x-amz-content-sha256': '0'.repeat(64),
      range: 'bytes=0-',
    },
  });
  results.push(['s3-query-and-headers', s3.failed === 0 && s3.status === 200 && s3.body === 'abc', s3]);
  results.push(['fragment-refused', (await call(`${sourceUrl}/direct#x`)).failed === 1]);
  results.push(['userinfo-refused', (await call(`http://user@127.0.0.1:${sourceUrl.split(':').pop()}/direct`)).failed === 1]);
  results.push(['cors-refusal', (await call(`${otherUrl}/direct`)).failed === 1]);

  const cancelControlBuffer = new SharedArrayBuffer(12 * 4);
  const cancelOutBuffer = new SharedArrayBuffer((32 + 16 * 1024) * 1024);
  const cancelControl = new Int32Array(cancelControlBuffer);
  const cancelWorker = make();
  const cancelId = requestId++;
  cancelWorker.postMessage({
    control: cancelControlBuffer,
    out: cancelOutBuffer,
    outSize: cancelOutBuffer.byteLength,
    headerLimit: 32 * 1024,
    requestLimit: 16 * 1024 * 1024,
    limit: 16 * 1024 * 1024,
    timeout: 10000,
    requestId: cancelId,
    url: `${sourceUrl}/cancel`,
    method: 'POST',
    headers: {authorization: 'Bearer fixture-only', 'content-type': 'text/plain'},
    body: new TextEncoder().encode('synthetic-only'),
  });
  const started = performance.now();
  for (;;) {
    if (Atomics.load(cancelControl, 0) === 2 || Atomics.load(cancelControl, 2) > 0) break;
    if (performance.now() - started > 3000) break;
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
  cancelWorker.postMessage({cancel: cancelId});
  for (;;) {
    if (Atomics.load(cancelControl, 0) === 3) break;
    if (performance.now() - started > 4000) break;
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
  const cancelElapsed = performance.now() - started;
  cancelWorker.terminate();
  results.push(['cancel-transport', Atomics.load(cancelControl, 0) === 3 && Atomics.load(cancelControl, 4) === 1 && cancelElapsed < 2000, {elapsed: cancelElapsed, state: Atomics.load(cancelControl, 0), failed: Atomics.load(cancelControl, 4)}]);
  return results;
}''',
        {'workerUrl': f'http://127.0.0.1:{source_port}/worker.js', 'sourceUrl': f'http://127.0.0.1:{source_port}', 'otherUrl': f'http://127.0.0.1:{other.server_port}'},
    )


def run(browser_name, executable=None):
    global other
    raw_sock, raw_contacts = raw_tls_probe_listener()
    servers = [ThreadingHTTPServer(('127.0.0.1', 0), Handler) for _ in range(2)]
    source, other = servers
    source.cancel_aborted = False
    source.cancel_completed = False
    for server in servers:
        threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        with sync_playwright() as p:
            browser_type = getattr(p, browser_name)
            kwargs = {'headless': True, 'timeout': 12000}
            if executable:
                kwargs['executable_path'] = executable
            if browser_name == 'chromium':
                kwargs['args'] = ['--no-sandbox', '--disable-dev-shm-usage']
            browser = browser_type.launch(**kwargs)
            context = browser.new_context()
            page = context.new_page()
            page.goto(f'http://127.0.0.1:{source.server_port}/')
            context.add_cookies([{'name': 'test', 'value': 'not-for-provider', 'url': page.url}])
            results = evaluate(page, source.server_port)
            browser.close()
        failures = [name for name, ok, *raw in results if not ok]
        seen = getattr(source, 'seen', {})
        direct_ok = (
            seen.get('authorization') == 'Bearer fixture-only'
            and seen.get('apikey') == 'anon-fixture-only'
            and seen.get('body') == 'synthetic-only'
            and not seen.get('cookie')
            and not seen.get('referer')
        )
        if not direct_ok:
            failures.append('credential-isolation')
        if contacts or raw_contacts['count']:
            failures.append('redirect-target-contact')
        if any(name == 'cancel-transport' for name, ok, *raw in results if ok) and not source.cancel_aborted:
            failures.append('cancel-server-still-writeable')
        s3_seen = getattr(source, 's3_seen', {})
        if not (
            s3_seen.get('path') == '/s3?list-type=2&prefix=x'
            and s3_seen.get('authorization') == 'AWS4-HMAC-SHA256 Credential=fixture'
            and s3_seen.get('x_amz_date') == '20261212T000000Z'
            and s3_seen.get('x_amz_content_sha256') == '0' * 64
            and s3_seen.get('range') == 'bytes=0-'
        ):
            failures.append('s3-headers-not-carried')
        print(json.dumps({'browser': browser_name, 'cases': len(results) + 1, 'failures': failures, 'raw': results[:1], 'targetContacts': len(contacts) + raw_contacts['count']}))
        return not failures
    finally:
        raw_sock.close()
        for server in servers:
            server.shutdown()
            server.server_close()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--browser', choices=['chromium', 'webkit', 'firefox'], default='chromium')
    parser.add_argument('--executable')
    args = parser.parse_args()
    raise SystemExit(0 if run(args.browser, args.executable) else 1)
