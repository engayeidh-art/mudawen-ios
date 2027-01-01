"""Stands in for the site in the simulator test: serves the test page and takes uploads like /m/ does."""
import http.server, json, os, sys

out = sys.argv[1]
here = os.path.dirname(os.path.abspath(__file__))
SW = "self.addEventListener('install',e=>{e.waitUntil(caches.open('t').then(c=>c.add('/test')));self.skipWaiting()});self.addEventListener('activate',e=>e.waitUntil(clients.claim()));self.addEventListener('fetch',e=>{if(e.request.mode==='navigate')e.respondWith(fetch(e.request).catch(()=>caches.match('/test')))});"


class H(http.server.BaseHTTPRequestHandler):
    def send(self, status, body, kind='application/json'):
        b = body if isinstance(body, bytes) else body.encode()
        self.send_response(status)
        self.send_header('content-type', kind)
        self.send_header('content-length', str(len(b)))
        self.send_header('cache-control', 'no-store')
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        if self.path == '/sw.js':
            return self.send(200, SW, 'text/javascript')
        self.send(200, open(os.path.join(here, 'test.html'), 'rb').read(), 'text/html; charset=utf-8')

    def body(self):
        return self.rfile.read(int(self.headers.get('content-length') or 0))

    def do_POST(self):
        with open(os.path.join(out, 'log.jsonl'), 'ab') as f:
            f.write(self.body() + b'\n')
        self.send(200, '{}')

    def do_PUT(self):
        b = self.body()
        auth = self.headers.get('authorization')
        name = self.path.split('?')[0].rsplit('/', 1)[-1]
        ok = auth == 'Bearer good'
        with open(os.path.join(out, 'uploads.jsonl'), 'a') as f:
            f.write(json.dumps({'id': name, 'ok': ok, 'type': self.headers.get('content-type'), 'bytes': len(b), 'jpeg': b[:2] == b'\xff\xd8'}) + '\n')
        self.send(200 if ok else 401, json.dumps({'ok': ok}))


http.server.ThreadingHTTPServer(('127.0.0.1', 8099), H).serve_forever()
