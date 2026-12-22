"""Rows 3-8 for all 8 libraries (fill 2026-12-21), JIT (flutter test), work Mac.
Every measurement in its own fresh process; ROUNDS rounds, library order
rotated by one each round. Per library per round: scale ops (rows 3-5: change
one, change all, dispose), plain update (row 6), derived update (row 7),
list append (row 8). Reports min / median / max over the rounds.
Writes results/fill_vm_rows.json. Run from the comparison folder:
  python3 tool/run_vm_fill.py [rounds]"""
import datetime, hashlib, json, os, re, shutil, statistics, subprocess, sys

LIBS = ['Lucia', 'Riverpod', 'BLoC', 'GetX', 'Provider', 'MobX', 'signals', 'Redux']
ROUNDS = int(sys.argv[1]) if len(sys.argv) > 1 else 5
# Optional focused re-run: env LIBS="Lucia Provider", ROWS="derived append",
# OUT=results/<name>.json (the default runs every row for every library).
LIBS = os.environ.get('LIBS', ' '.join(LIBS)).split()
ROWS = os.environ.get('ROWS', 'scale plain derived append').split()
OUT = os.environ.get('OUT', 'results/fill_vm_rows.json')
LUCIA_SRC = os.path.expanduser('~/Desktop/Lucia/packages/lucia/lib')


def lucia_hash():
    h = hashlib.sha1()
    for root, _, files in sorted(os.walk(LUCIA_SRC)):
        for f in sorted(files):
            if f.endswith('.dart'):
                h.update(f.encode()); h.update(open(os.path.join(root, f), 'rb').read())
    return h.hexdigest()[:12]


def flutter(args):
    out = subprocess.run(['flutter', 'test', *args], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(' '.join(args) + ' failed:\n' + out.stdout[-3000:])
    return out.stdout


def one(lib):
    r = {}
    if 'scale' in ROWS:
        o = flutter(['test/scale_bench_test.dart', '--plain-name', f'{lib}: scale ops'])
        sc = json.loads(re.search(rf'SCALE_OPS {re.escape(lib)} (\{{.*\}})', o).group(1))
        r = {'change_one': sc['change_one_ns'], 'change_all': sc['change_all_ns_per_holder'],
             'dispose': sc['dispose_ns_per_holder']}
    for row in [x for x in ('plain', 'derived') if x in ROWS]:
        o = flutter(['test/core_bench_test.dart', '--plain-name', f'{lib}: {row} '])
        m = re.search(rf'CORE {row} {re.escape(lib)} (\d+) (-?\d+)', o)
        r[row] = int(m.group(1)); r[row + '_listener_calls'] = int(m.group(2))
    if 'append' in ROWS:
        o = flutter(['test/collections_bench_test.dart', '--plain-name', f'{lib}: collection'])
        m = re.search(rf'COLL {re.escape(lib)} (\d+) (-?\d+)', o)
        r['append'] = int(m.group(1)); r['append_listener_calls'] = int(m.group(2))
    return r


keep = 'results/core_bench.json'
saved = open(keep).read() if os.path.exists(keep) else None
started = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
h0 = lucia_hash()
runs, loads = {l: [] for l in LIBS}, []
try:
    for r in range(ROUNDS):
        order = LIBS[r % len(LIBS):] + LIBS[:r % len(LIBS)]
        for lib in order:
            loads.append(os.getloadavg()[0])
            runs[lib].append(one(lib))
            print(f'round {r + 1} {lib}: {runs[lib][-1]}', flush=True)
finally:
    if saved is not None:
        open(keep, 'w').write(saved)
h1 = lucia_hash()
keys = [k for k in ['change_one', 'change_all', 'dispose', 'plain', 'derived', 'append']
        if k in runs[LIBS[0]][0]]
summary = {l: {k: [min(x[k] for x in runs[l]), statistics.median(x[k] for x in runs[l]),
                   max(x[k] for x in runs[l])] for k in keys} for l in LIBS}
for l in LIBS:
    for k in [x for x in ('plain', 'derived', 'append') if x in keys]:
        summary[l][k + '_listener_calls'] = runs[l][-1][k + '_listener_calls']
json.dump({'meta': {'started': started,
                    'finished': datetime.datetime.now().astimezone().isoformat(timespec='seconds'),
                    'lucia_src_sha1_start': h0, 'lucia_src_sha1_end': h1,
                    'lucia_changed_during_run': h0 != h1, 'rounds': ROUNDS,
                    'order': 'rotated by one library per round',
                    'load_avg_1min_min_max': [min(loads), max(loads)],
                    'units': 'ns; [min, median, max] over rounds; each round is one fresh '
                             'process per measurement, itself the median of 5 runs'},
           'summary': summary, 'runs': runs}, open(OUT, 'w'), indent=1)
for k in keys:
    print(k, ' '.join(f'{l} {summary[l][k][0]}-{summary[l][k][1]}-{summary[l][k][2]}' for l in LIBS))
print('lucia changed during run:', h0 != h1)
