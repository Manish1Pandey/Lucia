#!/usr/bin/env python3
"""Compare build variants of the lucia_net client on some scenarios.

  python3 tool/variants.py <rounds> <scenarios> <name=-Dflags;...> [others]

Each variant is client_bench compiled with its -D flags and run as
'lucia_net'; 'others' (comma list, default http,dio) run from the plain
build. Interleaved rounds, order reversed every other round. Prints
min/median/max per variant and metric. Run under the bench lock."""
import json, os, subprocess, sys, statistics, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rounds = int(sys.argv[1])
scenarios = sys.argv[2].split(',')
variants = [v.split('=', 1) for v in sys.argv[3].split(';') if v]
others = sys.argv[4].split(',') if len(sys.argv) > 4 else ['http', 'dio']
out = tempfile.mkdtemp()
def build(name, flags):
    subprocess.run(['dart', 'compile', 'exe', *[f for f in flags.split() if f], 'bin/client_bench.dart',
                    '-o', f'{out}/cb_{name}'], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
subprocess.run(['dart', 'compile', 'exe', 'bin/fast_server.dart', '-o', f'{out}/server'],
               cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
build('plain', '')
for name, flags in variants: build(name, flags)
entries = [(n, f'{out}/cb_{n}', 'lucia_net') for n, _ in variants] + [(c, f'{out}/cb_plain', c) for c in others]
runs = {}
for r in range(rounds):
    server = subprocess.Popen([f'{out}/server', '4'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    _, fast, state = server.stdout.readline().split()
    order = entries if r % 2 == 0 else list(reversed(entries))
    for sc in scenarios:
        for name, exe, client in order:
            p = subprocess.run([exe, client, sc, fast, state], capture_output=True, text=True, timeout=600)
            if p.returncode != 0:
                print('FAIL', name, sc, p.stderr[-500:], file=sys.stderr); continue
            d = json.loads(p.stdout.strip().splitlines()[-1])
            runs.setdefault(sc, {}).setdefault(name, []).append(d)
    server.stdin.close(); server.wait(timeout=10)
    print('round', r, 'done', file=sys.stderr, flush=True)
for sc, per in runs.items():
    print(f'== {sc}')
    for name, ds in per.items():
        keys = [k for k in ds[0] if isinstance(ds[0][k], (int, float)) and not isinstance(ds[0][k], bool)]
        cells = []
        for k in keys:
            xs = [d[k] for d in ds]
            cells.append(f'{k} {min(xs):.4g}/{statistics.median(xs):.4g}/{max(xs):.4g}')
        print(f'  {name:12} n={len(ds)}  ' + '  '.join(cells))
json.dump(runs, open(os.path.join(ROOT, 'results', 'variants_last.json'), 'w'), indent=1)
