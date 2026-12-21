import json,collections,statistics
rows=collections.defaultdict(list)
for l in open('results/mag.txt'):
    t,lib,j=l.strip().split(' ',2); d=json.loads(j); rows[(t,lib)].append(d)
libs=['Lucia','Riverpod','BLoC','GetX','Provider','MobX','signals','Redux']
def ns(t,lib,k,n):
    r=rows.get((t,lib)); 
    if not r: return None
    return statistics.median([x[k+'_ms_med'] for x in r])*1e6/n, min(x[k+'_ms_min'] for x in r)*1e6/n
print('| Library | JS change one ns/set | JS change all ns/set | WASM change one ns/set | WASM change all ns/set |\n|---|---|---|---|---|')
for lib in libs:
    cs=[]
    for tg in ['js','wasm']:
        t=('f'+tg) if lib in('GetX','Provider') else tg
        for k,n in (('change_one',2000000),('change_all',1000000)):
            v=ns(t,lib,k,n); cs.append('-' if v is None else f'{v[0]:.1f} ({v[1]:.1f})')
    print(f'| {lib} | '+' | '.join(cs)+' |')
for tg in ['fjs','fwasm']:
    v1=ns(tg,'Lucia','change_one',2000000); v2=ns(tg,'Lucia','change_all',1000000)
    print(f'Lucia via flutter build ({tg}): one {v1[0]:.1f} all {v2[0]:.1f}')
