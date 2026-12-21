import json,sys,collections
js=open(sys.argv[1],encoding='utf-8',errors='replace').read().split('\n')
m=json.load(open(sys.argv[1]+'.map'))
B64={c:i for i,c in enumerate('ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/')}
def vlq(seg):
    out=[];v=0;sh=0
    for ch in seg:
        d=B64[ch]; v+=(d&31)<<sh
        if d&32: sh+=5
        else:
            out.append(-(v>>1) if v&1 else v>>1); v=0; sh=0
    return out
srcs=m['sources']; names=m.get('names',[])
by_file=collections.Counter(); by_name=collections.Counter()
src=0; nm=0
for li,line in enumerate(m['mappings'].split(';')):
    if li>=len(js): break
    L=len(js[li]); col=0; prev=None
    segs=[vlq(s) for s in line.split(',') if s]
    pos=[]
    for f in segs:
        col+=f[0]
        if len(f)>=4:
            src+=f[1]
            if len(f)>=5: nm+=f[4]; pos.append((col,src,nm))
            else: pos.append((col,src,None))
        else: pos.append((col,None,None))
    for i,(c,s,n) in enumerate(pos):
        end=pos[i+1][0] if i+1<len(pos) else L
        if s is None: continue
        by_file[srcs[s]]+=end-c
        if n is not None and 'lucia' in srcs[s]: by_name[(srcs[s].split('/')[-1],names[n])]+=end-c
filt=sys.argv[2] if len(sys.argv)>2 else 'lucia'
tot=0
for f,v in by_file.most_common():
    if filt in f: print(v,f); tot+=v
print('total',tot)
for k,v in by_name.most_common(int(sys.argv[3]) if len(sys.argv)>3 else 40): print(v,k)
