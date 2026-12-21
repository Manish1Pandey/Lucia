import json,sys,collections
p=json.load(open(sys.argv[1])); nodes={n['id']:n for n in p['nodes']}
dt=p['timeDeltas']; self_=collections.Counter()
for s,d in zip(p['samples'],dt): self_[s]+=d
agg=collections.Counter()
for i,t in self_.items():
    cf=nodes[i]['callFrame']; agg[(cf['functionName'] or '(anon)')+' '+cf['url'].split('/')[-1][:20]+':'+str(cf['lineNumber'])]+=t
tot=sum(agg.values())
for k,v in agg.most_common(14): print(f'{100*v/tot:5.1f}%  {k}')
