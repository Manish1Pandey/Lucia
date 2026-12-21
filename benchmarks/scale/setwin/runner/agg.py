import json,sys,collections,statistics
rows=collections.defaultdict(list)
for l in open('results/raw.txt'):
    t,lib,j=l.strip().split(' ',2)
    try: rows[(t,lib)].append(json.loads(j))
    except Exception: print('BAD',t,lib,j[:80])
K=['create','change_one','change_all','dispose','flush']
def cell(t,lib,k):
    r=rows.get((t,lib))
    if not r: return None
    mins=[x[k+'_ms_min'] for x in r]; meds=[x[k+'_ms_med'] for x in r]
    return min(mins), statistics.median(meds)
def fmt(c): return '-' if c is None else f'{c[1]:.2f} ({c[0]:.2f})'
libs=['Lucia','Riverpod','BLoC','GetX','Provider','MobX','signals','Redux']
src={'js':{'GetX':'fjs','Provider':'fjs'},'wasm':{'GetX':'fwasm','Provider':'fwasm'}}
out=[]
for tgt in ['js','wasm']:
    out.append(f'\n### {tgt.upper()} (ms for 10,000 stores; median of per-load medians, (best single run))\n')
    out.append('| Library | method | create | change one (10k sets) | change all | dispose | empty flush |')
    out.append('|---|---|---|---|---|---|---|')
    for lib in libs:
        t=src[tgt].get(lib,tgt)
        out.append(f'| {lib} | {"flutter build web" if t.startswith("f") else "dart compile"} | '+' | '.join(fmt(cell(t,lib,k)) for k in K)+' |')
    if tgt:
        t='f'+tgt
        out.append(f'| Lucia (cross-check) | flutter build web | '+' | '.join(fmt(cell(t,'Lucia',k)) for k in K)+' |')
print('\n'.join(out))
