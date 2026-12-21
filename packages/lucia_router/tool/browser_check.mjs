// FR-57 in a real browser. Serves example/build/web (built from
// lib/browser_check.dart), opens it in headless Chrome and checks that
// back, forward, refresh and replace keep the whole stack.
//
//   cd example && flutter build web -t lib/browser_check.dart
//   node tool/browser_check.mjs
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { extname, join, normalize } from 'node:path';

const root = new URL('../example/build/web/', import.meta.url).pathname;
const chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.wasm': 'application/wasm', '.json': 'application/json', '.png': 'image/png' };

// Static files; any other path gets index.html (path URL strategy).
const server = createServer((req, res) => {
  const path = normalize(decodeURIComponent(new URL(req.url, 'http://x').pathname));
  let file = join(root, path);
  try { if (!statSync(file).isFile()) throw 0; } catch { file = join(root, 'index.html'); }
  res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' });
  res.end(readFileSync(file));
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
const base = `http://127.0.0.1:${server.address().port}`;

const profile = mkdtempSync(join(tmpdir(), 'lucia-chrome-'));
const browser = spawn(chrome, ['--headless=new', '--remote-debugging-port=0',
  `--user-data-dir=${profile}`, '--no-first-run', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
const wsUrl = await new Promise((resolve, reject) => {
  let text = '';
  browser.stderr.on('data', (d) => {
    text += d;
    const m = text.match(/DevTools listening on (ws:\S+)/);
    if (m) resolve(m[1]);
  });
  setTimeout(() => reject(new Error('Chrome did not start')), 20000);
});

const ws = new WebSocket(wsUrl);
await new Promise((r) => ws.addEventListener('open', r));
let nextId = 0;
const waiting = new Map();
ws.addEventListener('message', (e) => {
  const msg = JSON.parse(e.data);
  if (msg.id && waiting.has(msg.id)) {
    const { resolve, reject } = waiting.get(msg.id);
    waiting.delete(msg.id);
    msg.error ? reject(new Error(msg.error.message)) : resolve(msg.result);
  }
});
const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
  const id = ++nextId;
  waiting.set(id, { resolve, reject });
  ws.send(JSON.stringify({ id, method, params, sessionId }));
});

const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
const page = (method, params) => send(method, params, sessionId);
const evaluate = async (expression) =>
  (await page('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true })).result.value;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitFor(expected, what) {
  for (let i = 0; i < 100; i++) {
    const now = await state();
    if (now.title === expected.title && now.path === expected.path) return now;
    await sleep(100);
  }
  return state();
}
const state = async () => ({
  title: await evaluate('document.title'),
  path: await evaluate('location.pathname'),
  length: await evaluate('history.length'),
});

const results = [];
async function check(name, expected) {
  const got = await waitFor(expected);
  const ok = got.title === expected.title && got.path === expected.path &&
    (expected.length === undefined || got.length === expected.length);
  results.push(ok);
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}` + (ok ? '' : `\n      expected ${JSON.stringify(expected)}\n      got      ${JSON.stringify(got)}`));
  return got;
}
const nav = (op, to) => evaluate(`window.luciaNav(${JSON.stringify(op)}, ${JSON.stringify(to)})`);

try {
  await page('Page.enable');
  await page('Page.navigate', { url: `${base}/` });
  const start = await check('opens at /', { title: 'stack /', path: '/' });

  await nav('push', '/a');
  await check('push /a', { title: 'stack / | /a', path: '/a' });
  await nav('push', '/b');
  const top = await check('push /b adds history entries', {
    title: 'stack / | /a | /b', path: '/b', length: start.length + 2 });

  await evaluate('history.back()');
  await check('browser back', { title: 'stack / | /a', path: '/a' });
  await evaluate('history.forward()');
  await check('browser forward brings back the pushed screen', {
    title: 'stack / | /a | /b', path: '/b' });

  await page('Page.reload');
  await check('refresh keeps the whole stack', { title: 'stack / | /a | /b', path: '/b' });

  await nav('replace', '/c');
  await check('replace changes the entry, adds none', {
    title: 'stack / | /a | /c', path: '/c', length: top.length });

  await page('Page.navigate', { url: `${base}/a/items/7` });
  await check('a shared link opens with its parents', {
    title: 'stack /a | /a/items/7', path: '/a/items/7' });
} finally {
  ws.close();
  browser.kill();
  server.close();
  await sleep(300);
  rmSync(profile, { recursive: true, force: true });
}
const passed = results.filter(Boolean).length;
console.log(`${passed}/${results.length} passed`);
process.exit(passed === results.length ? 0 : 1);
