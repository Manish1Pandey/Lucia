"""Paired summary of the per-pass lines ("r<round> PASS <pass> <contender> <us>") written by
tool/fill_rebuild_interleaved.sh (rows 17/18) and tool/frame_interleaved.sh (row 11).

Inside one pass every contender runs once, back to back, so a slow moment of the machine
hits them alike: each (round, pass) is one pair. For each Lucia contender against each rival:
  * faster in how many pairs, and the exact two-sided sign test p over those pairs;
  * the median of the per-pair ratios (Lucia / rival);
  * in how many rounds Lucia is ahead (the round's median per-pair difference below 0).
A paired win needs p < 0.05 AND Lucia ahead in every round.
Usage: python3 tool/pass_paired_summary.py <file>"""
import math
import re
import statistics
import sys

v = {}  # contender -> {(round, pass): us}
for line in open(sys.argv[1]):
    m = re.match(r'r(\d+) PASS (\d+) (.+) ([\d.]+)$', line.strip())
    if m:
        v.setdefault(m.group(3), {})[(int(m.group(1)), int(m.group(2)))] = float(m.group(4))


def sign_p(wins, n):
    k = min(wins, n - wins)
    return min(1.0, 2 * sum(math.comb(n, j) for j in range(k + 1)) / 2 ** n)


groups = {}
for k in v:
    first = k.split(' ')[0]
    groups.setdefault(first if first in ('counter', 'list') else 'frame', []).append(k)

for g, ks in groups.items():
    print(f'== {g}')
    for k in ks:
        xs = list(v[k].values())
        print(f'  {k:28s} pairs={len(xs):3d} median {statistics.median(xs):8.2f}')
    for a in [k for k in ks if 'lucia' in k.lower()]:
        print(f'\n  {a}:')
        for b in ks:
            if b == a or 'lucia' in b.lower():
                continue
            keys = sorted(set(v[a]) & set(v[b]))
            wins = sum(v[a][key] < v[b][key] for key in keys)
            ratio = statistics.median(v[a][key] / v[b][key] for key in keys)
            rounds = sorted({r for r, _ in keys})
            ahead = sum(statistics.median(v[a][key] - v[b][key] for key in keys if key[0] == r) < 0
                        for r in rounds)
            p = sign_p(wins, len(keys))
            verdict = 'WIN' if p < 0.05 and ahead == len(rounds) and wins * 2 > len(keys) else 'no'
            print(f'    vs {b:26s} faster {wins:3d}/{len(keys)}  p={p:.1g}  ratio {ratio:.3f}  '
                  f'ahead in {ahead}/{len(rounds)} rounds  {verdict}')
