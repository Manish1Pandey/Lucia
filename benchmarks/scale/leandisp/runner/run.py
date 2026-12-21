#!/usr/bin/env python3
"""Usage: run.py <dir> <lib>   (env QS = extra query string)
Serves <dir>, opens it in a fresh headless Chrome, waits for the BENCH_RESULT
console line (read from Chrome's own log on stderr), prints the JSON. Same job as
run.mjs, with the standard library only (the bench Mac has no node)."""
import http.server, socketserver, threading, subprocess, sys, os, re, tempfile, shutil, json, time, urllib.parse
d, lib = sys.argv[1], sys.argv[2]
qs = os.environ.get('QS', '')
types = {'.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json'}
class H(http.server.SimpleHTTPRequestHandler):
    def __init__(s, *a, **k): super().__init__(*a, directory=d, **k)
    def log_message(s, *a): pass
    def guess_type(s, path):
        return types.get(os.path.splitext(path)[1], 'application/octet-stream')
    def end_headers(s):
        s.send_header('Cross-Origin-Opener-Policy', 'same-origin')
        s.send_header('Cross-Origin-Embedder-Policy', 'credentialless')
        super().end_headers()
srv = socketserver.ThreadingTCPServer(('127.0.0.1', 0), H)
srv.daemon_threads = True
threading.Thread(target=srv.serve_forever, daemon=True).start()
port = srv.server_address[1]
udir = tempfile.mkdtemp(prefix='luciaweb-chr-')
chrome = subprocess.Popen(['/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '--headless=new', f'--user-data-dir={udir}',
    '--no-first-run', '--no-default-browser-check', '--disable-gpu', '--disable-dev-shm-usage', '--disable-extensions', '--disable-background-timer-throttling', '--disable-renderer-backgrounding',
    '--disable-backgrounding-occluded-windows', '--enable-unsafe-swiftshader', '--enable-logging=stderr', '--v=0'] + (['--js-flags=--expose-gc'] if os.environ.get('GC') == '1' else []) + [
    f'http://127.0.0.1:{port}/?lib={urllib.parse.quote(lib)}' + ('&' + qs if qs else '')],
    stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, start_new_session=True)
import signal
def killall():
    try: os.killpg(chrome.pid, signal.SIGKILL)
    except Exception: pass
result = None; t0 = time.time(); tail = []
# Watchdog: a page that never prints BENCH_RESULT must not hold the bench lock.
wd = threading.Timer(float(os.environ.get('PAGE_TIMEOUT', '120')), killall); wd.daemon = True; wd.start()
for line in chrome.stderr:
    if 'BENCH_RESULT' in line:
        m = re.search(r'BENCH_RESULT (\{.*\})', line)
        if m:
            raw = m.group(1)
            # the console line is printed as a JS string literal: unescape \" if present
            try: json.loads(raw)
            except Exception: raw = raw.replace('\\"', '"')
            result = raw; break
    tail.append(line[:200]); tail = tail[-5:]
    if 'Uncaught' in line or 'Error' in line and 'CONSOLE' in line:
        tail.append('EXC ' + line[:300])
killall(); wd.cancel(); srv.shutdown(); shutil.rmtree(udir, ignore_errors=True)
print(result if result else 'TIMEOUT ' + ' | '.join(tail))
