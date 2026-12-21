"""Runs the comparison fairly: correctness + build counts in one run, and
every speed measurement in its own fresh process (3 processes per library,
median). Writes results/summary.json."""
import json, re, statistics, subprocess

LIBS = ['Lucia', 'Riverpod', 'BLoC', 'GetX', 'Provider', 'MobX', 'signals', 'Redux']

def run(args):
    out = subprocess.run(['flutter', 'test', *args], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(out.stdout[-3000:])
    return out.stdout

run(['test/scenario_test.dart', '--plain-name', 'scenario'])
run(['test/bloc_real_timers_test.dart'])
scenario = json.load(open('results/scenario.json'))

DERIVED = ['Lucia', 'Riverpod', 'MobX', 'signals']
frame, core, calls, coll = {}, {}, {}, {}
for lib in LIBS:
    f, c = [], {'plain': [], 'derived': []}
    for _ in range(3):
        f += [int(m) for m in re.findall(rf'FRAME {lib} (\d+)', run(['test/scenario_test.dart', '--plain-name', f'{lib}: frame cost']))]
        for row in (['plain', 'derived'] if lib in DERIVED else ['plain']):
            o = run(['test/core_bench_test.dart', '--plain-name', f'{lib}: {row} '])
            m = re.search(rf'CORE {row} {lib} (\d+) (-?\d+)', o)
            c[row].append(int(m.group(1))); calls[(row, lib)] = int(m.group(2))
        o = run(['test/collections_bench_test.dart', '--plain-name', f'{lib}: collection'])
        coll.setdefault(lib, []).append(int(re.search(rf'COLL {lib} (\d+) (-?\d+)', o).group(1)))
    frame[lib] = statistics.median(f)
    core[lib] = {row: statistics.median(v) if v else None for row, v in c.items()}
    print(lib, 'frame runs', f, 'core runs', c, 'collection runs', coll[lib], flush=True)

for lib in LIBS:
    scenario[lib]['us_per_frame_median'] = frame[lib]
    scenario[lib]['ns_plain_update_median'] = core[lib]['plain']
    scenario[lib]['ns_derived_update_median'] = core[lib]['derived']
    scenario[lib]['listener_calls_plain'] = calls[('plain', lib)]
    scenario[lib]['listener_calls_derived'] = calls.get(('derived', lib))
    scenario[lib]['ns_collection_append_median'] = statistics.median(coll[lib])
json.dump(scenario, open('results/summary.json', 'w'), indent=2)
print(json.dumps({k: {x: scenario[k][x] for x in ('lines', 'classes', 'top_level_globals', 'us_per_frame_median', 'ns_plain_update_median', 'ns_derived_update_median', 'listener_calls_plain', 'listener_calls_derived', 'ns_collection_append_median', 'builds_during_search', 'builds_during_2_adds')} for k in LIBS}, indent=1))
