"""Summarise tool/fill_rebuild_interleaved.sh or tool/frame_interleaved.sh output:
min / median / max per contender over the rounds, then for each Lucia contender the
paired wins (rounds where it is faster than the rival in the same process) and whether
the ranges are apart (Lucia's slowest round below the rival's fastest).
Usage: python3 tool/interleaved_summary.py <file>"""
import re, statistics, sys
v = {}
for line in open(sys.argv[1]):
    m = re.match(r'r(\d+) (?:ROT|FRAME) (.+) ([\d.]+)$', line.strip())
    if m:
        v.setdefault(m.group(2), {})[int(m.group(1))] = float(m.group(3))
for k, d in v.items():
    xs = list(d.values())
    print(f'{k:28s} n={len(xs):2d} {min(xs):8.2f} / {statistics.median(xs):8.2f} / {max(xs):8.2f}')
groups = {}
for k in v:
    g = k.split(' ')[0] if k.split(' ')[0] in ('counter', 'list') else 'frame'
    groups.setdefault(g, []).append(k)
for g, ks in groups.items():
    for a in [k for k in ks if 'lucia' in k.lower()]:
        print(f'\n{a}:')
        for b in ks:
            if b == a or 'lucia' in b.lower():
                continue
            rs = sorted(set(v[a]) & set(v[b]))
            wins = sum(v[a][r] < v[b][r] for r in rs)
            apart = max(v[a].values()) < min(v[b].values())
            gap = min(v[b].values()) - max(v[a].values())
            print(f'  vs {b:28s} paired {wins:2d}/{len(rs)}  {"APART" if apart else "overlap"} (rival min - Lucia max = {gap:+.2f})')
