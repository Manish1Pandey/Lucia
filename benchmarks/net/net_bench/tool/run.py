#!/usr/bin/env python3
"""Runs bin/client_bench.dart for every client and scenario against
bin/fast_server.dart, each in its own process, interleaved over rounds.

  python3 tool/run_net_bench.py [rounds] [out.json] [clients] [scenarios]

Every round (and the compile) holds the shared bench lock, so other jobs on
this Mac do not run timing work at the same time."""
import json, os, subprocess, sys, time, statistics

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# On the work Mac: the shared scratch bench lock. On the bench Mac (run
# through lucia-bench-remote/run.sh --bench, which holds the remote lock):
# NET_BENCH_REMOTE=1 skips the local lock and uses the dart on PATH.
REMOTE = os.environ.get('NET_BENCH_REMOTE') == '1'
LOCK = '/private/tmp/claude-502/s/987936340861/scratchpad/bench.lock'
OUT = os.path.join(os.environ.get('TMPDIR', '/tmp'), 'netbench') if REMOTE else '/private/tmp/claude-502/s/987936340861/scratchpad/netbench'
DART = 'dart' if REMOTE else os.path.expanduser('~') + '/Toolkit/flutter/bin/dart'
rounds = int(sys.argv[1]) if len(sys.argv) > 1 else 5
out_json = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else os.path.join(ROOT, 'results', 'net_bench.json')
clients = sys.argv[3].split(',') if len(sys.argv) > 3 else ['lucia_net', 'lucia_net_before', 'http', 'dio', 'raw']
# lucia_net_before: the same bench built against lucia_net as it was before
# this round (a copy of the backed-up sources next to the core snapshot).
BEFORE = os.environ.get('NET_BENCH_BEFORE', '/private/tmp/claude-502/s/987936340861/scratchpad/netws/net_bench_before')
scenarios = sys.argv[4].split(',') if len(sys.argv) > 4 else [
    'seq', 'par16', 'par64', 'download', 'json', 'json_slow', 'upload',
    'mem_download', 'mem_json', 'mem_upload', 'cancel', 'retry', 'timeout']
NO_RAW = {'cancel', 'retry', 'timeout'}

def lock():
    if REMOTE: return
    while True:
        try:
            os.mkdir(LOCK); return
        except FileExistsError:
            time.sleep(5)

def unlock():
    if REMOTE: return
    try: os.rmdir(LOCK)
    except FileNotFoundError: pass

os.makedirs(OUT, exist_ok=True)
lock()
try:
    for name in ['fast_server', 'client_bench']:
        subprocess.run([DART, 'compile', 'exe', f'bin/{name}.dart', '-o', f'{OUT}/{name}'],
                       cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
    if 'lucia_net_before' in clients:
        subprocess.run([DART, 'compile', 'exe', 'bin/client_bench.dart', '-o', f'{OUT}/client_bench_before'],
                       cwd=BEFORE, check=True, stdout=subprocess.DEVNULL)
finally:
    unlock()

runs = {}
for r in range(rounds):
    lock()
    try:
        server = subprocess.Popen([f'{OUT}/fast_server', '4'], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True)
        _, fast, state = server.stdout.readline().split()
        order = clients if r % 2 == 0 else list(reversed(clients))
        for sc in scenarios:
            for c in order:
                if c == 'raw' and sc in NO_RAW: continue
                exe, name = (f'{OUT}/client_bench_before', 'lucia_net') if c == 'lucia_net_before' else (f'{OUT}/client_bench', c)
                p = subprocess.run([exe, name, sc, fast, state],
                                   capture_output=True, text=True, timeout=600)
                if p.returncode != 0:
                    print(f'FAIL {c} {sc}: {p.stderr[-800:]}', file=sys.stderr); continue
                d = json.loads(p.stdout.strip().splitlines()[-1]); d['client'] = c
                runs.setdefault(sc, {}).setdefault(c, []).append(d)
                print(r, sc, c, {k: v for k, v in d.items() if k not in ('client', 'scenario')}, flush=True)
        server.stdin.close(); server.wait(timeout=10)
    finally:
        unlock()

summary = {}
for sc, per in runs.items():
    for c, ds in per.items():
        keys = [k for k in ds[0] if isinstance(ds[0][k], (int, float)) and not isinstance(ds[0][k], bool)]
        summary.setdefault(sc, {})[c] = {
            k: {'min': min(d[k] for d in ds), 'median': statistics.median(d[k] for d in ds),
                'max': max(d[k] for d in ds)} for k in keys}
        bools = [k for k in ds[0] if isinstance(ds[0][k], bool)]
        for k in bools:
            summary[sc][c][k] = all(d[k] for d in ds)
        summary[sc][c]['n'] = len(ds)
os.makedirs(os.path.dirname(out_json), exist_ok=True)
json.dump({'rounds': rounds, 'summary': summary, 'runs': runs}, open(out_json, 'w'), indent=1)
print('wrote', out_json)
