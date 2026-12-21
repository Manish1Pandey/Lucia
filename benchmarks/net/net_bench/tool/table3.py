#!/usr/bin/env python3
"""min / median / max for lucia_net, http, dio (and raw) per row, from a
run.py JSON. Verdict: win/loss only when the medians differ by more than
5% AND the ranges [min, max] of lucia_net and the best other do not
overlap; otherwise 'tie (noise)' or a 'lean'."""
import json, sys
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from table import rows, fmt  # noqa
data = json.load(open(sys.argv[1]))['summary']
clients = ['lucia_net', 'http', 'dio', 'raw']
print('| Row | ' + ' | '.join(clients) + ' | lucia_net vs best other |')
print('|---|' + '---|' * len(clients) + '---|')
for sc, key, label, higher in rows:
    per = data.get(sc, {})
    st = {c: per[c][key] for c in clients if c in per and key in per[c]}
    cells = [f"{fmt(st[c]['min'])} / **{fmt(st[c]['median'])}** / {fmt(st[c]['max'])}" if c in st else 'n/a' for c in clients]
    others = {c: s for c, s in st.items() if c in ('http', 'dio')}
    verdict = ''
    if 'lucia_net' in st and others:
        best = (max if higher else min)(others, key=lambda c: others[c]['median'])
        l, b = st['lucia_net'], others[best]
        ratio = (l['median'] / b['median']) if higher else (b['median'] / l['median'])
        apart = (l['min'] > b['max']) if higher else (l['max'] < b['min'])
        behind = (l['max'] < b['min']) if higher else (l['min'] > b['max'])
        if ratio > 1.05 and apart: v = 'win'
        elif ratio < 0.95 and behind: v = 'loss'
        elif ratio > 1.05: v = 'win (ranges overlap)'
        elif ratio < 0.95: v = 'behind (ranges overlap)'
        else: v = 'tie'
        verdict = f'{v} ×{ratio:.2f} vs {best}'
    print(f'| {label} | ' + ' | '.join(cells) + f' | {verdict} |')
