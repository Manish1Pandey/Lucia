import json,sys,collections
# usage: smap.py main.dart.js.map main.dart.js [filter]  -> bytes per source file (approx: each segment spans to next)
m=json.load(open(sys.argv[1])); js=open(sys.argv[2],encoding='utf-8').read().split('\n')
flt=sys.argv[3] if len(sys.argv)>3 else 'lucia'
B64={c:i for i,c in enumerate('ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/')}
def vlq(s):
    out=[];v=0;sh=0
    for ch in s:
        d=B64[ch]; v+=(d&31)<<sh
        if d&32: sh+=5
        else:
            neg=v&1; v>>=1; out.append(-v if neg else v); v=0; sh=0
    return out
srcs=m['sources']; names=m.get('names',[])
per=collections.Counter(); pername=collections.Counter()
src=0;sl=0;sc=0;nm=0
for li,line in enumerate(m['mappings'].split(';')):
    col=0; segs=[]
    for seg in line.split(','):
        if not seg: continue
        f=vlq(seg); col+=f[0]
        s=None; n=None
        if len(f)>=4:
            src+=f[1]; sl+=f[2]; sc+=f[3]; s=src
            if len(f)>=5: nm+=f[4]; n=nm
        segs.append((col,s,n))
    L=len(js[li]) if li<len(js) else 0
    for i,(c,s,n) in enumerate(segs):
        e=segs[i+1][0] if i+1<len(segs) else L
        k=srcs[s] if s is not None else '<none>'
        per[k]+=e-c
        if flt in k and n is not None: pername[(k.split('/')[-1],names[n])]+=e-c
tot=sum(per.values())
pk=collections.Counter()
for k,v in per.items():
    p=k.split('/lib/')[0].split('/')[-1] if '/lib/' in k else k[:40]
    pk[p]+=v
for k,v in per.most_common():
    if flt in k: print(v,k[-90:])
print('--- by package (top)')
for k,v in pk.most_common(25): print(v,k)
if len(sys.argv)>4:
    print('--- top names');
    for k,v in pername.most_common(int(sys.argv[4])): print(v,k)
