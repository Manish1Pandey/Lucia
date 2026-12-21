#!/usr/bin/env python3
"""tiesC copy of run.py: adds the `floor` client (bin/tiesc_floor.dart,
ping-pong and cancel), the least work any Dart client can do per round trip.

Runs bin/client_bench.dart for each client and scenario against the
package:grpc server (bin/server.dart), each in a fresh AOT process,
clients interleaved (order reversed every round).

  python3 tool/run.py [rounds] [out.json] [clients] [scenarios]

Meant for the bench Mac: `run.sh --bench lucia-grpc-comparison python3 tool/run.py 15`
(run.sh holds the bench lock)."""
import json, os, subprocess, sys, statistics, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(tempfile.gettempdir(), 'grpcbench_tiesc')
rounds = int(sys.argv[1]) if len(sys.argv) > 1 else 15
out_json = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else os.path.join(ROOT, 'results', 'grpc_bench.json')
clients = sys.argv[3].split(',') if len(sys.argv) > 3 and sys.argv[3] else ['lucia', 'grpc']
scenarios = sys.argv[4].split(',') if len(sys.argv) > 4 and sys.argv[4] else [
    'unary_seq', 'unary_par64', 'stream', 'pingpong', 'large', 'cancel', 'deadline', 'mem']

os.makedirs(OUT, exist_ok=True)
for name in ['server', 'client_bench', 'tiesc_floor']:
    subprocess.run(['dart', 'compile', 'exe', f'bin/{name}.dart', '-o', f'{OUT}/{name}'],
                   cwd=ROOT, check=True, stdout=subprocess.DEVNULL)

runs = {}
for r in range(rounds):
    server = subprocess.Popen([f'{OUT}/server', '4'], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True)
    port = server.stdout.readline().split()[1]
    order = clients if r % 2 == 0 else list(reversed(clients))
    for sc in scenarios:
        for c in order:
            if c == 'floor' and sc not in ('pingpong', 'cancel'):
                continue
            cmd = [f'{OUT}/tiesc_floor', port, sc] if c == 'floor' else [f'{OUT}/client_bench', c, sc, port]
            p = subprocess.run(cmd,
                               capture_output=True, text=True, timeout=600)
            if p.returncode != 0:
                print(f'FAIL {c} {sc}: {p.stderr[-800:]}', file=sys.stderr, flush=True)
                continue
            d = json.loads(p.stdout.strip().splitlines()[-1])
            runs.setdefault(sc, {}).setdefault(c, []).append(d)
            print(r, sc, c, {k: v for k, v in d.items() if k != 'scenario'}, flush=True)
    server.stdin.close(); server.wait(timeout=10)

summary = {}
for sc, per in runs.items():
    for c, ds in per.items():
        keys = [k for k in ds[0] if isinstance(ds[0][k], (int, float))]
        summary.setdefault(sc, {})[c] = {
            k: {'min': min(d[k] for d in ds), 'median': statistics.median(d[k] for d in ds),
                'max': max(d[k] for d in ds)} for k in keys}
        summary[sc][c]['n'] = len(ds)
os.makedirs(os.path.dirname(out_json), exist_ok=True)
json.dump({'rounds': rounds, 'summary': summary, 'runs': runs}, open(out_json, 'w'), indent=1)
for sc, per in summary.items():
    for c, m in per.items():
        print(sc, c, {k: (round(v['min'], 2), round(v['median'], 2), round(v['max'], 2)) for k, v in m.items() if k != 'n'})
print('wrote', out_json)
