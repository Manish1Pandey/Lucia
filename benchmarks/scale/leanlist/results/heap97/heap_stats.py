import json,re,sys,statistics as st,math
plat=sys.argv[2]; ref=sys.argv[3] if len(sys.argv)>3 else 'lucia_items'
recs=[json.loads(m.group(0)) for l in open(sys.argv[1]) for m in [re.search(r'\{"platform": "%s".*\}'%plat,l)] if m]
by={}
for r in recs:
  if 'settled_heap' in r: by.setdefault(r['lib'],[]).append(r)
def mw(a,b):
  allv=sorted([(x,0) for x in a]+[(x,1) for x in b]); R=[0,0]; i=0
  while i<len(allv):
    j=i
    while j<len(allv) and allv[j][0]==allv[i][0]: j+=1
    rk=(i+j+1)/2
    for k in range(i,j): R[allv[k][1]]+=rk
    i=j
  n1,n2=len(a),len(b);U=R[0]-n1*(n1+1)/2;mu=n1*n2/2;sd=math.sqrt(n1*n2*(n1+n2+1)/12)
  return math.erfc(abs((U-mu)/sd)/math.sqrt(2)), U
for k in ('settled_heap','stress_settled_heap'):
  print(k)
  for lib,v in sorted(by.items()):
    xs=[r[k] for r in v]; print(f'  {lib:12} n={len(xs)} median {st.median(xs)/1e6:.3f} MB min {min(xs)/1e6:.3f} max {max(xs)/1e6:.3f}')
  L=[r[k] for r in by[ref]]
  for o in sorted(by):
    if o!=ref:
      O=[r[k] for r in by[o]]; p,U=mw(L,O)
      print(f'  {ref} vs {o:12}: diff {(st.median(L)-st.median(O))/1e3:+.1f} KB, p={p:.4f}, U={U}, ranges {"overlap" if min(L)<=max(O) and min(O)<=max(L) else "apart"}')
