import json,os,gzip,sys,re
R=os.path.expanduser('~/Desktop/Lucia/benchmarks/size')
names=['baseline','lucia','getx','provider','riverpod','bloc','mobx','signals','redux']
def total(n):
    if 'children' in n and n['children']: return sum(total(c) for c in n['children'])
    return n.get('value',0)
def find(n,name):
    if n['n']==name: return n
    for c in n.get('children',[]):
        r=find(c,name)
        if r: return r
def apk(n):
    d=json.load(open(f'{R}/json/{n}.json'))
    a=find(d,'libapp.so (Dart AOT)'); return d, total(a), total(d)
def pkgs(n):
    s=open(f'{R}/{n}/pubspec.lock').read()
    return len(re.findall(r'^  \w[\w_]*:\n    dependency',s,re.M))
def web(n):
    p=f'{R}/webout/{n}/main.dart.js'
    b=open(p,'rb').read(); return len(b),len(gzip.compress(b,9))
rows={}
for n in names:
    try:
        d,aot,tot=apk(n); w=web(n)
    except Exception as e: print(n,e); continue
    rows[n]=dict(aot=aot,apk=tot,web=w[0],gz=w[1],pk=pkgs(n))
b=rows['baseline']
print('| lib | AOT delta | APK-content delta | web js delta | web gz delta | pkgs (lock) |')
for n,r in sorted(rows.items(),key=lambda x:x[1]['aot']):
    print(f"| {n} | {r['aot']-b['aot']:+} | {r['apk']-b['apk']:+} | {r['web']-b['web']:+} | {r['gz']-b['gz']:+} | {r['pk']} ({r['pk']-b['pk']:+}) |")
print(b)
