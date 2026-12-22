"""Summary of the paired row 16 run (integration_test/row16_ab_test.dart).
Usage: python3 tool/row16_ab_summary.py results/device_redmi_row16_ab.log"""
import json, math, sys

rows = []
for line in open(sys.argv[1]):
    i = line.find('LUCIA_AB ')
    if i >= 0:
        rows.append(json.loads(line[i + 9:])['ns'])

def sign_p(wins, n):
    """Two-sided sign test (exact binomial, p = 0.5)."""
    k = min(wins, n - wins)
    tail = sum(math.comb(n, j) for j in range(k + 1)) / 2 ** n
    return min(1.0, 2 * tail)

def q(v, f):
    v = sorted(v)
    return v[min(len(v) - 1, int(f * len(v)))]

print(f'{len(rows)} pairs, ns per append')
for suffix in ['', '/ff']:
    print('method', 'collection' if not suffix else 'floor-free')
    names = [n for n in rows[0] if n.endswith(suffix) and (suffix or '/' not in n)]
    for n in names:
        v = [r[n] for r in rows]
        print(f'  {n:14} min {min(v):6.1f}  p25 {q(v,.25):6.1f}  median {q(v,.5):6.1f}  p75 {q(v,.75):6.1f}  max {max(v):6.1f}')
    for lucia in ['Lucia' + suffix, 'Lucia-int' + suffix]:
        for rival in ['Provider' + suffix, 'GetX' + suffix]:
            ratios = [r[lucia] / r[rival] for r in rows]
            wins = sum(x < 1 for x in ratios)
            print(f'  {lucia} / {rival}: median ratio {q(ratios,.5):.3f}, '
                  f'faster in {wins}/{len(rows)} pairs, sign test p={sign_p(wins, len(rows)):.2g}')
