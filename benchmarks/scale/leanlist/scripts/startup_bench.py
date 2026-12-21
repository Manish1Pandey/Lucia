#!/usr/bin/env python3
"""Cold-start and memory bench for the 9 minimal apps in ../apps (runs on the bench Mac).

usage (cwd = lucia-e2e/startup):
  python3 scripts/startup_bench.py build <android|ios|macos|web> [libs...]
  python3 scripts/startup_bench.py android [rounds] [mem_rounds]
  python3 scripts/startup_bench.py ios     [rounds] [mem_rounds]
  python3 scripts/startup_bench.py macos   [rounds] [mem_rounds]
  python3 scripts/startup_bench.py web <js|wasm> [rounds] [mem_rounds]

Every run appends one JSON object per launch to results/<platform>.jsonl.
Order inside each round is shuffled (seeded by the round number), so libraries are interleaved.
Each app prints LB_FIRST_FRAME wall_us=<epoch us> when its first frame is rasterized, then
LB_SETTLED (6 s later), makes 10,000 state changes (LB_STRESSED) and LB_STRESS_SETTLED 6 s later.
"""
import glob
import http.server
import json
import os
import random
import re
import shutil
import signal
import socketserver
import subprocess
import sys
import tempfile
import threading
import time

LIBS = ['baseline', 'lucia', 'getx', 'bloc', 'riverpod', 'provider', 'mobx', 'signals', 'redux']
# LB_LIBS=lucia,bloc limits a run to some apps; LB_SUFFIX=_x writes <platform>_x.jsonl (kept apart from the main run).
if os.environ.get('LB_LIBS'):
    LIBS = os.environ['LB_LIBS'].split(',')
SUFFIX = os.environ.get('LB_SUFFIX', '')
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPS = os.path.join(HERE, 'apps')
DATA = os.path.join(HERE, 'results')  # results/ is never deleted by sync.sh and is copied back by run.sh
os.makedirs(DATA, exist_ok=True)
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
SIM_NAME = 'iPhone 17'
EMU = 'emulator-5554'


def sh(cmd, check=True, timeout=None, **kw):
    r = subprocess.run(cmd, shell=isinstance(cmd, str), capture_output=True, text=True, timeout=timeout, **kw)
    if check and r.returncode != 0:
        raise RuntimeError('%s failed (%d): %s' % (cmd, r.returncode, (r.stdout + r.stderr)[-2000:]))
    return r.stdout


def log(*a):
    print(time.strftime('%H:%M:%S'), *a, flush=True)


def record(platform, obj):
    obj['ts'] = time.time()
    if SUFFIX:
        obj['platform'] = obj.get('platform', platform) + SUFFIX
    with open(os.path.join(DATA, platform + SUFFIX + '.jsonl'), 'a') as f:
        f.write(json.dumps(obj) + '\n')
    log(platform, json.dumps(obj))


def order(rnd):
    libs = LIBS[:]
    random.Random(1000 + rnd).shuffle(libs)
    return libs


# ---------------------------------------------------------------- build
def build(platform, libs):
    for lib in libs:
        d = os.path.join(APPS, lib)
        t = time.time()
        if platform == 'android':
            cmd = 'flutter build apk --release --target-platform android-arm64'
        elif platform == 'ios':
            cmd = 'flutter build ios --simulator --debug --no-codesign'
        elif platform == 'macos':
            cmd = 'flutter build macos --release'
        elif platform == 'web':
            cmd = ('flutter build web --release --no-web-resources-cdn -o build/web_js && '
                   'flutter build web --release --wasm --no-web-resources-cdn -o build/web_wasm')
        r = subprocess.run(cmd, shell=True, cwd=d, capture_output=True, text=True)
        out = r.stdout + r.stderr
        signing = [l for l in out.splitlines() if 'sign' in l.lower()][:3]
        log('build', platform, lib, 'rc=%d' % r.returncode, '%.0fs' % (time.time() - t), signing)
        if r.returncode != 0:
            print(out[-3000:])
            sys.exit(1)


# ---------------------------------------------------------------- android
def adb(*a, check=True, timeout=60):
    return sh(['adb', '-s', EMU] + list(a), check=check, timeout=timeout)


def android_boot():
    if EMU not in sh('adb devices'):
        log('booting emulator (headless)')
        subprocess.Popen(['emulator', '-avd', 'lucia_bench', '-port', '5554', '-no-window', '-no-audio',
                          '-no-boot-anim', '-no-snapshot-save'],
                         stdout=open(os.path.join(DATA, 'emulator.log'), 'w'), stderr=subprocess.STDOUT,
                         start_new_session=True)
    sh(['adb', '-s', EMU, 'wait-for-device'], timeout=300)
    for _ in range(150):
        if adb('shell', 'getprop', 'sys.boot_completed', check=False).strip() == '1':
            break
        time.sleep(2)
    log('emulator booted; settling 90 s')
    time.sleep(90)


def android_pkg(lib):
    return 'dev.size.size_' + lib


def wait_logcat(marker, timeout):
    end = time.time() + timeout
    while time.time() < end:
        out = adb('logcat', '-d', '-s', 'flutter:I', check=False)
        if marker in out:
            return out
        time.sleep(0.5)
    return None


def meminfo(pkg):
    out = adb('shell', 'dumpsys', 'meminfo', pkg, check=False)
    m = re.search(r'TOTAL PSS:\s+(\d+)', out)
    rss = re.search(r'TOTAL RSS:\s+(\d+)', out)
    if not m:  # older layout: "TOTAL  <pss> ..."
        m = re.search(r'^\s*TOTAL\s+(\d+)', out, re.M)
    native = re.search(r'Native Heap\s+(\d+)', out)
    return {'pss_kb': int(m.group(1)) if m else None, 'rss_kb': int(rss.group(1)) if rss else None,
            'native_pss_kb': int(native.group(1)) if native else None}


def android(rounds, mem_rounds):
    android_boot()
    try:
        acts = {}
        for lib in LIBS:
            apk = os.path.join(APPS, lib, 'build/app/outputs/flutter-apk/app-release.apk')
            adb('install', '-r', apk, timeout=180)
            acts[lib] = adb('shell', 'cmd', 'package', 'resolve-activity', '--brief', '-c',
                            'android.intent.category.LAUNCHER', android_pkg(lib)).strip().splitlines()[-1]
        log('installed', acts)
        # one warm-up launch per app (first launch after install does dexopt etc.), not recorded
        for lib in LIBS:
            adb('shell', 'am', 'start', '-W', '-n', acts[lib])
            time.sleep(3)
            adb('shell', 'am', 'force-stop', android_pkg(lib))
        for rnd in range(rounds):
            for lib in order(rnd):
                pkg = android_pkg(lib)
                adb('shell', 'am', 'force-stop', pkg)
                time.sleep(1.5)
                adb('logcat', '-c', check=False)
                out = adb('shell', 'am', 'start', '-W', '-n', acts[lib])
                tt = re.search(r'TotalTime:\s+(\d+)', out)
                wt = re.search(r'WaitTime:\s+(\d+)', out)
                rec = {'platform': 'android', 'lib': lib, 'round': rnd,
                       'total_ms': int(tt.group(1)) if tt else None, 'wait_ms': int(wt.group(1)) if wt else None}
                ff = wait_logcat('LB_FIRST_FRAME', 15)
                rec['first_frame_seen'] = ff is not None
                if rnd < mem_rounds:
                    if wait_logcat('LB_SETTLED', 20):
                        rec['settled'] = meminfo(pkg)
                    st = wait_logcat('LB_STRESS_SETTLED', 60)
                    if st:
                        m = re.search(r'LB_STRESSED changes=(\d+) frames=(\d+) ms=(\d+)', st)
                        rec['stress'] = {'changes': int(m.group(1)), 'frames': int(m.group(2)),
                                         'ms': int(m.group(3))} if m else None
                        rec['after_10k'] = meminfo(pkg)
                else:
                    time.sleep(1)
                adb('shell', 'am', 'force-stop', pkg)
                record('android', rec)
    finally:
        adb('emu', 'kill', check=False)


# ---------------------------------------------------------------- iOS simulator / macOS helpers
def now_us():
    return int(time.time() * 1e6)


def wait_file(path, pattern, timeout):
    """Waits until [pattern] shows up in [path] (or any of a list of paths)."""
    end = time.time() + timeout
    rx = re.compile(pattern)
    paths = path if isinstance(path, list) else [path]
    while time.time() < end:
        for p in paths:
            try:
                with open(p, errors='replace') as f:
                    m = rx.search(f.read())
                if m:
                    return m
            except FileNotFoundError:
                pass
        time.sleep(0.05)
    return None


def mac_markers(lib, lp):
    """stdout log plus the marker file in the sandbox container tmp or the user temp dir."""
    with open(os.path.join(APPS, lib, 'macos/Runner/Configs/AppInfo.xcconfig')) as f:
        bid = re.search(r'PRODUCT_BUNDLE_IDENTIFIER = ([\w.]+)', f.read()).group(1)
    files = [os.path.expanduser('~/Library/Containers/%s/Data/tmp/lb_markers.txt' % bid),
             os.path.join(tempfile.gettempdir(), 'lb_markers.txt')]
    for f in files:
        if os.path.exists(f):
            os.remove(f)
    return [lp] + files


def footprint(pid):
    out = sh(['footprint', '-p', str(pid)], check=False)
    m = re.search(r'Footprint:\s+([\d.]+)\s*(KB|MB|GB)', out)
    if not m:
        out = sh(['vmmap', '--summary', str(pid)], check=False)
        m = re.search(r'Physical footprint:\s+([\d.]+)([KMG])', out)
    if not m:
        return None
    v = float(m.group(1))
    unit = m.group(2)[0]
    return int(v * {'K': 1, 'M': 1024, 'G': 1024 * 1024}[unit])


def mem_phase(rec, pid, logpath):
    if wait_file(logpath, r'LB_SETTLED', 20):
        rec['settled_footprint_kb'] = footprint(pid)
    m = wait_file(logpath, r'LB_STRESSED changes=(\d+) frames=(\d+) ms=(\d+)', 60)
    if m:
        rec['stress'] = {'changes': int(m.group(1)), 'frames': int(m.group(2)), 'ms': int(m.group(3))}
    if wait_file(logpath, r'LB_STRESS_SETTLED', 20):
        rec['after_10k_footprint_kb'] = footprint(pid)


def sim_udid():
    out = sh('xcrun simctl list devices available -j')
    for rt, devs in json.loads(out)['devices'].items():
        for d in devs:
            if d['name'] == SIM_NAME:
                return d['udid']
    raise RuntimeError('no ' + SIM_NAME)


def ios_bundle(lib):
    with open(os.path.join(APPS, lib, 'ios/Runner.xcodeproj/project.pbxproj')) as f:
        ids = re.findall(r'PRODUCT_BUNDLE_IDENTIFIER = ([\w.]+);', f.read())
    return [i for i in ids if not i.endswith('RunnerTests')][0]


def ios(rounds, mem_rounds):
    udid = sim_udid()
    sh(['xcrun', 'simctl', 'boot', udid], check=False)
    sh(['xcrun', 'simctl', 'bootstatus', udid, '-b'], timeout=300)
    log('simulator booted; settling 60 s')
    time.sleep(60)
    try:
        for lib in LIBS:
            sh(['xcrun', 'simctl', 'install', udid, os.path.join(APPS, lib, 'build/ios/iphonesimulator/Runner.app')])
        markers = {}
        warm_fail = 0
        for lib in LIBS:  # warm-up launch per app, not recorded
            b = ios_bundle(lib)
            data = sh(['xcrun', 'simctl', 'get_app_container', udid, b, 'data']).strip()
            markers[lib] = os.path.join(data, 'tmp', 'lb_markers.txt')
            sh(['xcrun', 'simctl', 'launch', udid, b])
            ok = wait_file(markers[lib], r'LB_FIRST_FRAME', 60)
            log('warm-up', lib, 'first frame seen' if ok else 'NO FIRST FRAME')
            sh(['xcrun', 'simctl', 'terminate', udid, b], check=False)
            warm_fail += 0 if ok else 1
        if warm_fail == len(LIBS):
            log('ABORT: no app showed a first frame on the simulator')
            record('ios', {'platform': 'ios_sim_debug', 'error': 'no first frame in warm-up for any app'})
            return
        for rnd in range(rounds):
            for lib in order(rnd):
                b = ios_bundle(lib)
                sh(['xcrun', 'simctl', 'terminate', udid, b], check=False)
                lp = markers[lib]
                if os.path.exists(lp):
                    os.remove(lp)
                time.sleep(1.5)
                t0 = now_us()
                out = sh(['xcrun', 'simctl', 'launch', udid, b])
                pm = re.search(r': (\d+)', out)
                m = wait_file(lp, r'LB_FIRST_FRAME wall_us=(\d+)(?: main_us=(\d+))?', 30)
                rec = {'platform': 'ios_sim_debug', 'lib': lib, 'round': rnd,
                       'first_frame_ms': (int(m.group(1)) - t0) / 1000.0 if m else None}
                if m and m.group(2):
                    rec['main_ms'] = (int(m.group(2)) - t0) / 1000.0
                if rnd < mem_rounds and m and pm:
                    mem_phase(rec, int(pm.group(1)), lp)
                sh(['xcrun', 'simctl', 'terminate', udid, b], check=False)
                record('ios', rec)
    finally:
        sh(['xcrun', 'simctl', 'shutdown', udid], check=False)


def macos_app(lib):
    return glob.glob(os.path.join(APPS, lib, 'build/macos/Build/Products/Release/*.app'))[0]


def macos(rounds, mem_rounds):
    tmp = tempfile.mkdtemp(prefix='lbmac')
    warm_fail = 0
    try:
        for lib in LIBS:  # warm-up (first launch does code-signature checks), not recorded
            app = macos_app(lib)
            exe = os.path.join(app, 'Contents/MacOS', os.path.basename(app)[:-4])
            lp = os.path.join(tmp, 'warm_%s.log' % lib)
            watch = mac_markers(lib, lp)
            p = subprocess.Popen([exe], stdout=open(lp, 'w'), stderr=subprocess.STDOUT, start_new_session=True)
            ok = wait_file(watch, r'LB_FIRST_FRAME', 30)
            log('warm-up', lib, 'first frame seen' if ok else 'NO FIRST FRAME (screen locked?)')
            p.terminate(); p.wait()
            if not ok:
                warm_fail += 1
        if warm_fail == len(LIBS):
            log('ABORT: no app rendered a first frame (the remote screen must be on and unlocked)')
            record('macos', {'platform': 'macos', 'error': 'no first frame in warm-up for any app'})
            return
        for rnd in range(rounds):
            for lib in order(rnd):
                app = macos_app(lib)
                exe = os.path.join(app, 'Contents/MacOS', os.path.basename(app)[:-4])
                lp = os.path.join(tmp, '%s_%d.log' % (lib, rnd))
                watch = mac_markers(lib, lp)
                time.sleep(1.5)
                t0 = now_us()
                p = subprocess.Popen([exe], stdout=open(lp, 'w'), stderr=subprocess.STDOUT, start_new_session=True)
                m = wait_file(watch, r'LB_FIRST_FRAME wall_us=(\d+)', 30)
                rec = {'platform': 'macos', 'lib': lib, 'round': rnd,
                       'first_frame_ms': (int(m.group(1)) - t0) / 1000.0 if m else None}
                if rnd < mem_rounds and m:
                    mem_phase(rec, p.pid, watch)
                p.terminate()
                try:
                    p.wait(10)
                except Exception:
                    p.kill()
                record('macos', rec)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


# ---------------------------------------------------------------- web (headless Chrome)
EVENTS = []


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = dict(http.server.SimpleHTTPRequestHandler.extensions_map,
                          **{'.wasm': 'application/wasm', '.mjs': 'text/javascript', '.js': 'text/javascript'})

    def end_headers(self):
        self.send_header('Cross-Origin-Opener-Policy', 'same-origin')
        self.send_header('Cross-Origin-Embedder-Policy', 'require-corp')
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()

    def do_GET(self):
        if self.path.startswith('/__lb?'):
            q = dict(kv.split('=', 1) for kv in self.path[6:].split('&'))
            EVENTS.append((time.time(), q))
            self.send_response(204)
            self.end_headers()
            return
        return super().do_GET()

    def log_message(self, *a):
        pass


def web(variant, rounds, mem_rounds):
    port = 8731 if variant == 'js' else 8732
    roots = {lib: os.path.join(APPS, lib, 'build/web_' + variant) for lib in LIBS}
    state = {'root': None}

    class H(Handler):
        def __init__(self, *a, **kw):
            super().__init__(*a, directory=state['root'], **kw)

    socketserver.ThreadingTCPServer.allow_reuse_address = True
    srv = socketserver.ThreadingTCPServer(('127.0.0.1', port), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()

    def run_once(lib, need_mem):
        state['root'] = roots[lib]
        del EVENTS[:]
        prof = tempfile.mkdtemp(prefix='chr-lb')
        p = subprocess.Popen([CHROME, '--headless=new', '--user-data-dir=' + prof, '--no-first-run',
                              '--no-default-browser-check', '--disable-extensions', '--enable-precise-memory-info',
                              '--js-flags=--expose-gc', '--window-size=412,915',
                              'http://127.0.0.1:%d/' % port],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        want = 'stress_settled' if need_mem else 'ffe'
        end = time.time() + (60 if need_mem else 30)
        while time.time() < end and not any(q['ev'] == want for _, q in EVENTS):
            time.sleep(0.05)
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except Exception:
            pass
        p.wait()
        shutil.rmtree(prof, ignore_errors=True)
        ev = {q['ev']: q for _, q in EVENTS}
        rec = {'platform': 'web_' + variant, 'lib': lib,
               'ffe_ms': float(ev['ffe']['t']) if 'ffe' in ev else None,
               'first_frame_rasterized_ms': float(ev['first']['t']) if 'first' in ev else None}
        if need_mem:
            for k in ('settled', 'stressed', 'stress_settled'):
                if k in ev:
                    rec[k + '_heap'] = int(ev[k]['heap'])
        return rec

    try:
        seen = 0
        for lib in LIBS:  # warm-up of the OS file cache, not recorded
            w = run_once(lib, False)
            log('warm-up', variant, lib, w)
            seen += 1 if w.get('ffe_ms') is not None else 0
        if seen == 0:
            log('ABORT: no page reported flutter-first-frame')
            record('web_' + variant, {'platform': 'web_' + variant, 'error': 'no first frame in warm-up'})
            return
        mem_ok = True
        for rnd in range(rounds):
            for lib in order(rnd):
                rec = run_once(lib, rnd < mem_rounds and mem_ok)
                if rnd < mem_rounds and mem_ok and 'settled_heap' not in rec:
                    mem_ok = False  # the page never reported memory: do not wait 60 s on every launch
                    log('memory events missing; startup only from here', rec)
                rec['round'] = rnd
                record('web_' + variant, rec)
                time.sleep(1)
    finally:
        srv.shutdown()


if __name__ == '__main__':
    a = sys.argv[1:]
    if a[0] == 'build':
        build(a[1], a[2:] or LIBS)
    elif a[0] == 'android':
        android(int(a[1]) if len(a) > 1 else 12, int(a[2]) if len(a) > 2 else 5)
    elif a[0] == 'ios':
        ios(int(a[1]) if len(a) > 1 else 10, int(a[2]) if len(a) > 2 else 4)
    elif a[0] == 'macos':
        macos(int(a[1]) if len(a) > 1 else 10, int(a[2]) if len(a) > 2 else 4)
    elif a[0] == 'web':
        web(a[1], int(a[2]) if len(a) > 2 else 10, int(a[3]) if len(a) > 3 else 3)
