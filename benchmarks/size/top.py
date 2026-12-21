import json,sys
def find(n,name):
    if n['n']==name: return n
    for c in n.get('children',[]):
        r=find(c,name)
        if r: return r
def leaves(n,path=''):
    ch=n.get('children')
    if not ch: yield path,n.get('value',0); return
    for c in ch: yield from leaves(c,path+' > '+c['n'].split('/')[-1])
lib=sys.argv[1]
d=json.load(open(f'json/{lib}.json'))
a=find(d,'libapp.so (Dart AOT)')
for pkn in sys.argv[2:]:
    n=find(a,pkn); print('==',pkn)
    for p,v in sorted(leaves(n),key=lambda x:-x[1])[:int(25)]: print(v,p[:150])
