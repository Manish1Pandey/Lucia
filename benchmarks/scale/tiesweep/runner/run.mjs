// Usage: node run.mjs <dir> <lib> [--profile out.cpuprofile]
// Serves <dir>, opens it in headless Chrome (fresh profile = fresh process),
// waits for the BENCH_RESULT console line, prints it.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import os from 'node:os';

const [dir, lib, ...rest] = process.argv.slice(2);
const extra = process.env.QS ? '&' + process.env.QS : '';
const profIdx = rest.indexOf('--profile');
const profOut = profIdx >= 0 ? rest[profIdx + 1] : null;
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json' };
const srv = http.createServer((q, r) => {
  const p = path.join(dir, decodeURIComponent(new URL(q.url, 'http://x').pathname));
  const f = fs.existsSync(p) && fs.statSync(p).isDirectory() ? path.join(p, 'index.html') : p;
  if (!fs.existsSync(f)) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { 'content-type': types[path.extname(f)] || 'application/octet-stream', 'cross-origin-opener-policy': 'same-origin', 'cross-origin-embedder-policy': 'credentialless' });
  fs.createReadStream(f).pipe(r);
}).listen(0);
await new Promise((r) => srv.on('listening', r));
const port = srv.address().port;
const udir = fs.mkdtempSync(path.join(os.tmpdir(), 'chr-'));
const chrome = spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', [
  '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${udir}`, '--no-first-run',
  '--disable-extensions', '--disable-background-timer-throttling', '--disable-renderer-backgrounding',
  '--disable-backgrounding-occluded-windows', '--enable-unsafe-swiftshader', 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });
const wsUrl = await new Promise((res, rej) => {
  let buf = '';
  chrome.stderr.on('data', (d) => { buf += d; const m = buf.match(/ws:\/\/[^\s]+/); if (m) res(m[0]); });
  setTimeout(() => rej(new Error('chrome start timeout')), 30000);
});
const ws = new WebSocket(wsUrl);
await new Promise((r) => (ws.onopen = r));
let id = 0; const pending = new Map(); let onEvent = () => {};
ws.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); } else onEvent(m); };
const send = (method, params = {}, sessionId) => new Promise((r) => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params, sessionId })); });
const { result: { targetId } } = await send('Target.createTarget', { url: 'about:blank' });
const { result: { sessionId } } = await send('Target.attachToTarget', { targetId, flatten: true });
let done; const finished = new Promise((r) => (done = r));
const logs = [];
onEvent = (m) => {
  if (m.method === 'Runtime.consoleAPICalled') {
    const t = m.params.args.map((a) => a.value ?? a.description ?? '').join(' ');
    logs.push(t);
    if (t.startsWith('BENCH_RESULT')) done(t.slice(13));
  } else if (m.method === 'Runtime.exceptionThrown') { logs.push('EXC ' + JSON.stringify(m.params.exceptionDetails).slice(0, 3000)); }
};
await send('Runtime.enable', {}, sessionId);
if (profOut) { await send('Profiler.enable', {}, sessionId); await send('Profiler.setSamplingInterval', { interval: 100 }, sessionId); await send('Profiler.start', {}, sessionId); }
await send('Page.navigate', { url: `http://localhost:${port}/?lib=${encodeURIComponent(lib)}${extra}` }, sessionId);
const timeout = setTimeout(() => done('TIMEOUT ' + logs.join(' | ').slice(0, 4000)), 240000);
const out = await finished; clearTimeout(timeout);
if (profOut) { const r = await send('Profiler.stop', {}, sessionId); fs.writeFileSync(profOut, JSON.stringify(r.result.profile)); }
console.log(out);
ws.close(); chrome.kill('SIGKILL'); srv.close(); fs.rmSync(udir, { recursive: true, force: true });
process.exit(0);
