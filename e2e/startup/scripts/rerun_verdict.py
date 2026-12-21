#!/usr/bin/env python3
"""Verdicts for the n=15 re-runs of rows 90 (iOS sim debug first frame, Lucia vs BLoC) and
94 (Android PSS after 10,000 changes, Lucia vs Redux), with Holm and Bonferroni adjustment.

Reads *_rerun.jsonl from the copied-back bench results. Two adjustments are reported:
- Holm over the 2 re-run tests (one planned comparison per row);
- Bonferroni with m = 7 (the original rows compared Lucia with 7 libraries and picked the best one).
"""
import glob
import json
import os
import statistics as st

HOME = os.path.expanduser('~')
SRC = HOME + '/Desktop/Lucia/tools/remote/results/*lucia-e2e_startup*/results/*_rerun.jsonl'
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'results')


def get(r, path):
    for p in path.split('.'):
        if not isinstance(r, dict) or p not in r or r[p] is None:
            return None
        r = r[p]
    return r


def mwu_p(a, b):
    """Two-sided Mann-Whitney U p-value (normal approximation, tie-corrected); same as aggregate.py."""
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


rows = []
for f in glob.glob(SRC):
    rows += [json.loads(l) for l in open(f) if l.strip()]

tests = [
    ('90', 'iOS Simulator first frame, debug', 'ios_sim_debug_rerun', 'first_frame_ms', 'bloc', 1, 'ms'),
    ('94', 'Android PSS after 10,000 changes', 'android_rerun', 'after_10k.pss_kb', 'redux', 1024, 'MB'),
]
res = []
for row, label, plat, path, rival, div, unit in tests:
    vals = {}
    for lib in ('lucia', rival):
        vals[lib] = [get(r, path) / div for r in rows
                     if r.get('platform') == plat and r.get('lib') == lib and get(r, path) is not None]
    if not vals['lucia'] or not vals[rival]:
        print('row %s: no data' % row)
        continue
    p = mwu_p(vals['lucia'], vals[rival])
    res.append([row, label, rival, unit, vals, p])

m = len(res)
order = sorted(range(m), key=lambda i: res[i][5])
holm = [None] * m
running = 0.0
for rank, i in enumerate(order):
    running = max(running, min(1.0, (m - rank) * res[i][5]))
    holm[i] = running
out = {}
for i, (row, label, rival, unit, vals, p) in enumerate(res):
    lu, rv = vals['lucia'], vals[rival]
    ml, mr = st.median(lu), st.median(rv)
    bonf7 = min(1.0, 7 * p)
    if holm[i] < 0.05:
        verdict = 'Win' if ml < mr else 'Loss'
    else:
        verdict = 'Tie'
    print('row %s %s: Lucia n=%d min/med/max %.1f/%.1f/%.1f %s; %s n=%d %.1f/%.1f/%.1f; '
          'raw p=%.3f, Holm(m=%d) p=%.3f, Bonferroni(m=7) p=%.3f -> %s'
          % (row, label, len(lu), min(lu), ml, max(lu), unit, rival, len(rv), min(rv), mr, max(rv),
             p, m, holm[i], bonf7, verdict))
    out[row] = dict(label=label, rival=rival, unit=unit, lucia=lu, rival_values=rv, p=p, holm=holm[i],
                    bonferroni7=bonf7, verdict=verdict)
with open(os.path.join(OUT, 'rerun_verdict.json'), 'w') as f:
    json.dump(out, f, indent=1)

# iOS split: launch -> main (engine, VM, kernel) and main -> first frame (app + library), all apps of the re-run.
print('\niOS debug split (median ms, n):')
for lib in ('baseline', 'bloc', 'lucia', 'lucia_direct'):
    ff = [r['first_frame_ms'] for r in rows if r.get('platform') == 'ios_sim_debug_rerun' and r.get('lib') == lib
          and r.get('first_frame_ms') is not None]
    mm = [r['main_ms'] for r in rows if r.get('platform') == 'ios_sim_debug_rerun' and r.get('lib') == lib
          and r.get('main_ms') is not None and r.get('first_frame_ms') is not None]
    fm = [r['first_frame_ms'] - r['main_ms'] for r in rows if r.get('platform') == 'ios_sim_debug_rerun'
          and r.get('lib') == lib and r.get('main_ms') is not None and r.get('first_frame_ms') is not None]
    if ff:
        print('  %-13s first frame %.1f (min %.1f max %.1f, n %d); launch->main %s; main->frame %s' % (
            lib, st.median(ff), min(ff), max(ff), len(ff),
            '%.1f' % st.median(mm) if mm else '-', '%.1f' % st.median(fm) if fm else '-'))
