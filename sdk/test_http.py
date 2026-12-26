"""Run SDKs against a private loopback server. Reject unexpected credentials and paths."""
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Host(BaseHTTPRequestHandler):
    def do_GET(self):
        public = self.path in ('/health', '/metrics')
        valid = (self.headers.get('Authorization') == (None if public else 'Bearer fixture')
                 and self.headers.get('X-Kiqside-Client') == 'api')
        self.server.seen.append((self.command, self.path))
        self.send_response(200 if valid else 403)
        self.end_headers()
        self.wfile.write(b'sample 1' if self.path == '/metrics' else b'{"ok":true}')

    do_POST = do_GET


with ThreadingHTTPServer(('127.0.0.1', 0), Host) as host:
    host.seen = []
    threading.Thread(target=host.serve_forever, daemon=True).start()
    subprocess.run([*sys.argv[1:], f'http://127.0.0.1:{host.server_port}'], check=True, timeout=30)
    host.shutdown()
    assert host.seen == [
        ('GET', '/health'), ('GET', '/metrics'), ('GET', '/stats'), ('GET', '/openapi.json'),
        ('POST', '/jobs'), ('GET', '/jobs/a%20b'), ('GET', '/workflows/a%20b'),
        ('POST', '/workflows/a%20b/signals/go')
    ]
