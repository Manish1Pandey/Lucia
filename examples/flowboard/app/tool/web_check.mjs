// The release web build in headless Chrome: deep links, back, forward,
// refresh, no console errors, screenshots for the look check.
//   flutter build web --release -t integration_test/web_check.dart --dart-define=FLOWBOARD_API=http://127.0.0.1:8099
//   node tool/web_check.mjs <screenshot dir>
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { extname, join, normalize } from 'node:path';

const root = new URL('../build/web/', import.meta.url).pathname;
const shots = process.argv[2];
const chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.wasm': 'application/wasm', '.json': 'application/json', '.png': 'image/png',
  '.ttf': 'font/ttf', '.otf': 'font/otf' };

const server = createServer((req, res) => {
  const path = normalize(decodeURIComponent(new URL(req.url, 'http://x').pathname));
  let file = join(root, path);
  try { if (!statSync(file).isFile()) throw 0; } catch { file = join(root, 'index.html'); }
  res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' });
  res.end(readFileSync(file));
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
const base = `http://127.0.0.1:${server.address().port}`;

const profile = mkdtempSync(join(tmpdir(), 'flowboard-chrome-'));
const browser = spawn(chrome, ['--headless=new', '--remote-debugging-port=0', '--window-size=1280,860',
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
const problems = [];
ws.addEventListener('message', (e) => {
  const msg = JSON.parse(e.data);
  if (msg.id && waiting.has(msg.id)) {
    const { resolve, reject } = waiting.get(msg.id);
    waiting.delete(msg.id);
    msg.error ? reject(new Error(msg.error.message)) : resolve(msg.result);
  } else if (msg.method === 'Runtime.exceptionThrown') {
    problems.push(msg.params.exceptionDetails.exception?.description ?? msg.params.exceptionDetails.text);
  } else if (msg.method === 'Runtime.consoleAPICalled' && msg.params.type === 'error') {
    problems.push(msg.params.args.map((a) => a.value ?? a.description).join(' '));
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
const evaluate = async (expression) => {
  const r = await page('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
  if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? 'evaluate failed');
  return r.result.value;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const ready = () => evaluate('typeof window.flowboard === "object"');
const state = async () => ({ ...(await evaluate('window.flowboard.state()')), location: await evaluate('location.pathname') });

const results = [];
async function check(name, test) {
  let got;
  for (let i = 0; i < 100; i++) {
    try { if (await ready()) { got = await state(); if (test(got)) break; } } catch {}
    await sleep(100);
  }
  const ok = got !== undefined && test(got);
  results.push(ok);
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}` + (ok ? '' : `\n      got ${JSON.stringify(got)}`));
}
async function shot(name) {
  await sleep(1200); // let entrance animations finish
  const { data } = await page('Page.captureScreenshot', { format: 'png' });
  if (shots) writeFileSync(join(shots, `${name}.png`), Buffer.from(data, 'base64'));
}

try {
  await page('Page.enable');
  await page('Runtime.enable');
  await page('Emulation.setDeviceMetricsOverride', { width: 1280, height: 860, deviceScaleFactor: 1, mobile: false });

  await page('Page.navigate', { url: `${base}/board` });
  await check('signed out, a link to /board lands on /sign-in', (s) => s.location === '/sign-in' && !s.signedIn);
  await shot('1-sign-in');

  await evaluate(`window.flowboard.signUp('web-${Date.now()}@example.com')`);
  await check('signing up opens the board', (s) => s.location === '/board' && s.signedIn);
  const id = await evaluate(`(async () => {
    const a = await window.flowboard.create('Design review');
    await window.flowboard.create('Write onboarding guide');
    await window.flowboard.create('Plan sprint 14');
    return a;
  })()`);
  await check('three tasks created over real HTTP (CORS)', (s) => s.tasks === 3);
  await shot('2-board');

  await page('Page.navigate', { url: `${base}/board/tasks/${id}` });
  await check('a shared task link opens it, signed in from localStorage', (s) =>
    s.location === `/board/tasks/${id}` && s.path === `/board/tasks/${id}` && s.signedIn);
  await shot('3-task');

  await evaluate('history.back()');
  await check('browser back returns to the board', (s) => s.location === '/board');
  await evaluate('history.forward()');
  await check('browser forward reopens the task', (s) => s.location === `/board/tasks/${id}`);

  await page('Page.reload');
  await check('refresh keeps the task open', (s) => s.location === `/board/tasks/${id}` && s.signedIn);

  await evaluate(`window.flowboard.go('/board/tasks/${id}/delete')`);
  await check('the delete dialog has its own URL', (s) => s.location === `/board/tasks/${id}/delete`);
  await shot('4-delete-dialog');
  await evaluate('history.back()');
  await check('back closes the dialog', (s) => s.location === `/board/tasks/${id}`);

  for (const [path, name] of [['/search', '5-search'], ['/focus', '6-focus'], ['/insights', '7-insights'], ['/profile', '8-profile']]) {
    await evaluate(`window.flowboard.go('${path}')`);
    await check(`${path} opens`, (s) => s.location === path);
    await shot(name);
  }

  await page('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true });
  await evaluate(`window.flowboard.go('/board')`);
  await check('phone size: board', (s) => s.location === '/board');
  await shot('9-phone-board');
  await evaluate(`window.flowboard.go('/board/tasks/${id}')`);
  await check('phone size: task', (s) => s.location === `/board/tasks/${id}`);
  await shot('10-phone-task');

  results.push(problems.length === 0);
  console.log(`${problems.length === 0 ? 'PASS' : 'FAIL'}  no errors in the browser console` +
    (problems.length ? '\n      ' + problems.slice(0, 5).join('\n      ') : ''));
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
