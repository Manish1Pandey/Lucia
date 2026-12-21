#!/usr/bin/env python3
"""Collects startup/memory results copied back by run.sh and prints markdown tables.

usage: python3 aggregate.py            (reads ~/Desktop/Lucia/tools/remote/results/*lucia-e2e_startup*/results/*.jsonl,
                                        copies them to ../results/, prints tables)
"""
import glob
import json
import os
import shutil
import statistics

HOME = os.path.expanduser('~')
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(HERE, 'results')
os.makedirs(OUT, exist_ok=True)
LIBS = ['baseline', 'lucia', 'getx', 'bloc', 'riverpod', 'provider', 'mobx', 'signals', 'redux']

# 20261219-220533: web validation round run as a test (not a bench) after the web hook fix: not used.
SKIP = ('20261219-220533',)
for f in glob.glob(HOME + '/Desktop/Lucia/tools/remote/results/*lucia-e2e_startup*/results/*.jsonl'):
    run = os.path.basename(os.path.dirname(os.path.dirname(f)))
    if run.startswith(SKIP):
        continue
    shutil.copy(f, os.path.join(OUT, run + '__' + os.path.basename(f)))

rows = []
for f in sorted(glob.glob(OUT + '/*.jsonl')):
    with open(f) as fh:
        rows += [json.loads(l) for l in fh if l.strip()]


def get(r, path):
    for p in path.split('.'):
        if not isinstance(r, dict) or p not in r or r[p] is None:
            return None
        r = r[p]
    return r


METRICS = {
    # platform: [(label, path, unit divisor, unit)]
    'android': [('cold start (am start -W TotalTime)', 'total_ms', 1, 'ms'),
                ('PSS settled', 'settled.pss_kb', 1024, 'MB'),
                ('PSS after 10,000 changes', 'after_10k.pss_kb', 1024, 'MB'),
                ('10,000 changes over 200 frames', 'stress.ms', 1, 'ms')],
    'ios_sim_debug': [('time to first frame (debug, simulator)', 'first_frame_ms', 1, 'ms'),
                      ('footprint settled', 'settled_footprint_kb', 1024, 'MB'),
                      ('footprint after 10,000 changes', 'after_10k_footprint_kb', 1024, 'MB'),
                      ('10,000 changes over 200 frames', 'stress.ms', 1, 'ms')],
    'macos': [('time to first frame (release)', 'first_frame_ms', 1, 'ms'),
              ('footprint settled', 'settled_footprint_kb', 1024, 'MB'),
              ('footprint after 10,000 changes', 'after_10k_footprint_kb', 1024, 'MB'),
              ('10,000 changes over 200 frames', 'stress.ms', 1, 'ms')],
    'web_js': [('flutter-first-frame (ms after navigation start)', 'ffe_ms', 1, 'ms'),
               ('JS heap settled (after gc())', 'settled_heap', 1024 * 1024, 'MB'),
               ('JS heap after 10,000 changes (after gc())', 'stress_settled_heap', 1024 * 1024, 'MB')],
    'web_wasm': [('flutter-first-frame (ms after navigation start)', 'ffe_ms', 1, 'ms'),
                 ('JS heap settled (after gc())', 'settled_heap', 1024 * 1024, 'MB'),
                 ('JS heap after 10,000 changes (after gc())', 'stress_settled_heap', 1024 * 1024, 'MB')],
}


def mwu_p(a, b):
    """Two-sided Mann-Whitney U p-value (normal approximation, tie-corrected)."""
    import math
    allv = sorted([(v, 0) for v in a] + [(v, 1) for v in b])
    ranks = [0.0] * len(allv)
    i = 0
    ties = 0.0
    while i < len(allv):
        j = i
        while j + 1 < len(allv) and allv[j + 1][0] == allv[i][0]:
            j += 1
        for k in range(i, j + 1):
            ranks[k] = (i + j) / 2.0 + 1
        t = j - i + 1
        ties += t ** 3 - t
        i = j + 1
    n1, n2 = len(a), len(b)
    r1 = sum(r for r, (v, g) in zip(ranks, allv) if g == 0)
    u = r1 - n1 * (n1 + 1) / 2.0
    n = n1 + n2
    var = n1 * n2 / 12.0 * ((n + 1) - ties / (n * (n - 1)))
    if var <= 0:
        return 1.0
    z = (u - n1 * n2 / 2.0) / math.sqrt(var)
    return math.erfc(abs(z) / math.sqrt(2))


def fmt(v, div):
    return '%.1f' % (v / div) if div != 1 else ('%.0f' % v if v >= 100 else '%.1f' % v)


summary = {}
for plat, metrics in METRICS.items():
    pr = [r for r in rows if r.get('platform') == plat]
    if not pr:
        continue
    print('\n### %s (%d launches)\n' % (plat, len(pr)))
    for label, path, div, unit in metrics:
        vals = {lib: [get(r, path) for r in pr if r['lib'] == lib and get(r, path) is not None] for lib in LIBS}
        if not any(vals.values()):
            continue
        med = {lib: statistics.median(v) for lib, v in vals.items() if v}
        base = med.get('baseline')
        libs8 = sorted([l for l in med if l != 'baseline'], key=lambda l: med[l])
        rank = libs8.index('lucia') + 1 if 'lucia' in libs8 else None
        best = [l for l in libs8 if l != 'lucia'][0]
        p = mwu_p(vals['lucia'], vals[best]) if vals.get('lucia') and vals.get(best) else None
        verdict = ('Win' if rank == 1 and p is not None and p < 0.05 else
                   'Loss' if rank != 1 and p is not None and p < 0.05 else 'Tie (p >= 0.05)')
        summary[(plat, label)] = (rank, len(libs8), med, base, div, unit, best, p, verdict)
        print('%s (%s): Lucia rank %s of %d (1 = smallest); best other: %s; Lucia vs %s Mann-Whitney p = %s -> %s\n'
              % (label, unit, rank, len(libs8), best, best, '%.3f' % p if p is not None else '-', verdict))
        print('| Library | n | min | median | max | median - baseline |')
        print('|---|---:|---:|---:|---:|---:|')
        for lib in ['baseline'] + libs8:
            v = vals[lib]
            d = '' if lib == 'baseline' or base is None else ('%+.1f' % ((med[lib] - base) / div))
            name = '**Lucia**' if lib == 'lucia' else lib
            print('| %s | %d | %s | %s | %s | %s |' % (name, len(v), fmt(min(v), div), fmt(med[lib], div),
                                                     fmt(max(v), div), d))
        print()

with open(os.path.join(OUT, 'summary.json'), 'w') as fh:
    json.dump({'%s|%s' % k: {'rank': v[0], 'of': v[1], 'median': v[2], 'baseline': v[3], 'div': v[4], 'unit': v[5],
                             'best_other': v[6], 'p': v[7], 'verdict': v[8]}
               for k, v in summary.items()}, fh, indent=1)
