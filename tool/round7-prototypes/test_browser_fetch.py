"""Synthetic loopback Chromium worker test; not a Wasm integration test."""
import pathlib, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from playwright.sync_api import sync_playwright

worker = pathlib.Path(__file__).with_name('own_fetch_worker.js').read_bytes()
contacts = []
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def send(self, code, body=b'', **headers):
        self.send_response(code)
        for k,v in headers.items(): self.send_header(k.replace('_','-'), str(v))
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        try: self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError): pass
    def do_GET(self): self.dispatch()
    def do_POST(self): self.dispatch()
    def dispatch(self):
        body = self.rfile.read(int(self.headers.get('Content-Length', 0)))
        if self.path == '/': self.send(200, b'<html>synthetic test</html>', Content_Type='text/html')
        elif self.path == '/worker.js': self.send(200, worker, Content_Type='text/javascript')
        elif self.path == '/target':
            contacts.append(self.server.server_port); self.send(200, b'wrong destination')
        elif self.path.startswith('/redirect/'):
            _,_,status,mode = self.path.split('/')
            target = '/target' if mode == 'same' else f'http://127.0.0.1:{other.server_port}/target'
            self.send(int(status), Location=target)
        elif self.path == '/direct':
            assert self.headers.get('Authorization') == 'Bearer fixture-only'
            assert body == b'synthetic-only'
            assert not self.headers.get('Cookie')
            self.send(200, b'ok')
        elif self.path == '/large': self.send(200, b'x'*1000)
        elif self.path == '/slow': time.sleep(1); self.send(200, b'late')
        else: self.send(404)
servers = [ThreadingHTTPServer(('127.0.0.1',0),Handler) for _ in range(2)]
source,other=servers
for server in servers: threading.Thread(target=server.serve_forever,daemon=True).start()
try:
    with sync_playwright() as p:
        browser=p.chromium.launch(executable_path='/usr/bin/chromium',headless=True,args=['--no-sandbox','--disable-dev-shm-usage'],timeout=12000)
        page=browser.new_page(); page.goto(f'http://127.0.0.1:{source.server_port}/')
        page.context.add_cookies([{'name':'test','value':'not-for-provider','url':page.url}])
        results=page.evaluate('''async () => {
          const worker = new Worker('/worker.js'); let id=0;
          const request = (url, extras={}) => new Promise((resolve,reject) => {
            const thisId=++id; const timer=setTimeout(()=>reject(Error('worker timeout')),5000);
            worker.onmessage=({data})=>{if(data.id===thisId){clearTimeout(timer);resolve(data)}};
            worker.onerror=e=>{clearTimeout(timer);reject(Error(e.message))};
            worker.postMessage({id:thisId,url,method:'POST',headers:{Authorization:'Bearer fixture-only'},body:'synthetic-only',...extras});
          });
          const results=[];
          try {
            for(const code of [301,302,303,307,308]) for(const mode of ['same','cross'])
              results.push([`${code}/${mode}`,!(await request(`/redirect/${code}/${mode}`)).ok]);
            const direct=await request('/direct');
            results.push(['direct',direct.ok && direct.status===200 && new TextDecoder().decode(direct.body)==='ok']);
            results.push(['limit',!(await request('/large',{limit:128})).ok]);
            results.push(['timeout',!(await request('/slow',{timeout:100})).ok]);
            return results;
          } finally {worker.terminate()}
        }''')
        browser.close()
    for case,ok in results: print(case, 'PASS' if ok else 'FAIL')
    assert all(ok for _,ok in results), results
    assert not contacts, contacts
    print(f'PASS: {len(results)} cases; {len(contacts)} redirect-target contacts')
finally:
    for server in servers: server.shutdown(); server.server_close()
