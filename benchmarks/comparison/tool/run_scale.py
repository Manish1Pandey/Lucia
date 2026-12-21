"""Runs test/scale_bench_test.dart: every library in its own fresh process,
3 processes per library per metric (rounds interleave the libraries), median.
Writes results/scale.json. Run from the lucia-comparison folder."""
import datetime, hashlib, json, os, re, statistics, subprocess, sys

LIBS = ['Lucia', 'Riverpod', 'BLoC', 'GetX', 'Provider', 'MobX', 'signals', 'Redux']
ROUNDS = 3
LUCIA_SRC = os.path.expanduser('~/Desktop/Lucia/packages/lucia/lib')

def lucia_hash():
    h = hashlib.sha1()
    for root, _, files in sorted(os.walk(LUCIA_SRC)):
        for f in sorted(files):
            if f.endswith('.dart'):
                h.update(f.encode()); h.update(open(os.path.join(root, f), 'rb').read())
    return h.hexdigest()[:12]

def load():
    return os.getloadavg()[0]

def run(lib, kind):
    args = ['flutter', 'test']
    if kind == 'memory':
        args.append('--enable-vmservice')
    args += ['test/scale_bench_test.dart', '--plain-name', f'{lib}: scale {kind}']
    out = subprocess.run(args, capture_output=True, text=True)
    tag = 'SCALE_MEM' if kind == 'memory' else 'SCALE_OPS'
    m = re.search(rf'{tag} {re.escape(lib)} (\{{.*\}})', out.stdout)
    if out.returncode != 0 or not m:
        raise SystemExit(f'{lib} {kind} failed:\n' + out.stdout[-3000:])
    return json.loads(m.group(1))

started = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
hash_start = lucia_hash()
mem, ops, loads = {l: [] for l in LIBS}, {l: [] for l in LIBS}, []
for r in range(ROUNDS):
    for lib in LIBS:
        loads.append(load())
        mem[lib].append(run(lib, 'memory'))
        loads.append(load())
        ops[lib].append(run(lib, 'ops'))
        print(f'round {r+1} {lib}: mem {mem[lib][-1]["heap_bytes_per_holder"]:.1f} B, '
              f'ops {ops[lib][-1]}', flush=True)
finished = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
hash_end = lucia_hash()

def med(rows, key):
    return statistics.median(x[key] for x in rows)

out = {
    'meta': {
        'started': started, 'finished': finished,
        'lucia_src_sha1_start': hash_start, 'lucia_src_sha1_end': hash_end,
        'lucia_changed_during_run': hash_start != hash_end,
        'processes_per_library_per_metric': ROUNDS,
        'load_avg_1min_min_max': [min(loads), max(loads)],
        'memory_method': 'flutter test --enable-vmservice; in-process VM service: '
            '_collectAllGarbage then getMemoryUsage.heapUsage before/after creating '
            '100000 holders (each with one listener), kept reachable; minus harness '
            'list slots (slot size measured with a 1,000,000-slot List); median of 3 processes.',
        'ops_method': '10000 holders each with one listener; warm-up 20 runs or 0.5 s; '
            'median of 5 runs per process; median of 3 processes. change_one = 10000 sets '
            'of one holder among 10000; change_one_alone = same with a population of 1. '
            'Async listeners (streams) are flushed inside the timed region.',
    },
    'memory': {}, 'ops': {},
}
for lib in LIBS:
    rows = mem[lib]
    out['memory'][lib] = {
        'heap_bytes_per_holder': med(rows, 'heap_bytes_per_holder'),
        'heap_bytes_per_holder_runs': [round(x['heap_bytes_per_holder'], 1) for x in rows],
        'heap_bytes_per_holder_raw': med(rows, 'heap_bytes_per_holder_raw'),
        'rss_bytes_per_holder_runs_unreliable': [round(x['rss_bytes_per_holder'], 1) for x in rows],
        'slot_bytes': med(rows, 'slot_bytes'),
        'listener_ok': all(x['listener_ok'] for x in rows),
        'top_classes': rows[-1]['top_classes'],
    }
    out['ops'][lib] = {k: med(ops[lib], k) for k in ops[lib][0] if k != 'holders'}
    out['ops'][lib]['runs'] = ops[lib]
json.dump(out, open('results/scale.json', 'w'), indent=2)
print(json.dumps({l: {'mem': round(out['memory'][l]['heap_bytes_per_holder'], 1),
                      **{k: round(v, 1) for k, v in out['ops'][l].items() if k != 'runs'}} for l in LIBS}, indent=1))
print('lucia changed during run:', hash_start != hash_end, 'load', min(loads), max(loads))
