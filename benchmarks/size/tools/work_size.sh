#!/bin/zsh
# usage: tools/work_size.sh tag app...  -> AOT (analyze-size libapp leaves), APK content, web js/gz, wasm/gz per app
export PATH=$HOME/Toolkit/flutter/bin:$PATH
R=~/Desktop/Lucia/benchmarks/size; T=$1; shift
O=${SIZE_OUT:-${TMPDIR:-/tmp}/lucia_size}/$T; mkdir -p $O
for n in "$@"; do
  cd $R/$n; flutter pub get >/dev/null 2>&1
  flutter build apk --release --split-per-abi --analyze-size --target-platform android-arm64 > $O/$n.apk.log 2>&1 || echo "APK FAIL $n"
  f=$(ls -t ~/.flutter-devtools/apk-code-size-analysis_*.json | head -1); cp $f $O/$n.apk.json
  flutter build web --release -o $O/$n.web > $O/$n.web.log 2>&1 || echo "WEB FAIL $n"
  flutter build web --release --wasm -o $O/$n.wasm > $O/$n.wasm.log 2>&1 || echo "WASM FAIL $n"
  python3 -I - $O $n <<'PY'
import json,sys,gzip,subprocess
O,n=sys.argv[1],sys.argv[2]
def total(x):
    c=x.get('children')
    return sum(total(k) for k in c) if c else x.get('value',0)
def find(x,name):
    if x['n']==name: return x
    for c in x.get('children',[]):
        r=find(c,name)
        if r: return r
d=json.load(open(f'{O}/{n}.apk.json'))
aot=total(find(d,'libapp.so (Dart AOT)')); apk=total(d)
js=open(f'{O}/{n}.web/main.dart.js','rb').read()
w=open(f'{O}/{n}.wasm/main.dart.wasm','rb').read()
print(f"SIZE {n} aot={aot} apk={apk} js={len(js)} jsgz={len(subprocess.run(['gzip','-9c',f'{O}/{n}.web/main.dart.js'],capture_output=True).stdout)} wasm={len(w)} wasmgz={len(subprocess.run(['gzip','-9c',f'{O}/{n}.wasm/main.dart.wasm'],capture_output=True).stdout)}")
PY
done
