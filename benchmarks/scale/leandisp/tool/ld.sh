#!/bin/zsh
# usage: tool/ld.sh <rounds> <variants...>   (lean2: LeanIntCell dispose on web)
# Builds pure dart2js -O4 and dart2wasm -O2 of bin/bench_pure.dart once per lib variant
# (snap_<v>/lucia), then interleaved rounds: every variant x target x {Lucia, LuciaLean},
# each in a fresh headless Chrome. DR = dispose rounds (10 -> 100k cells, 30 -> 300k).
cd "$(dirname $0)/.."; H=$PWD; R=$1; shift; V=($@); B=$H/build/ld
cp pubspec.yaml /tmp/ld_pubspec.$$ 2>/dev/null
for v in $V; do
  if [[ $SKIPBUILD != 1 ]]; then
    rm -rf $B/$v; mkdir -p $B/$v/js $B/$v/wasm
    sed "s#path: snapshot/lucia#path: snap_$v/lucia#" /tmp/ld_pubspec.$$ > pubspec.yaml
    flutter pub get >/dev/null 2>&1 || { echo "PUBGET FAIL $v"; }
    cp tpl/js/index.html $B/$v/js/; cp tpl/wasm/index.html $B/$v/wasm/
    dart compile js -O4 -Ddart.vm.product=true -o $B/$v/js/bench.js bin/bench_pure.dart 2>&1 | grep -i error | head -3
    dart compile wasm -O2 -Ddart.vm.product=true -o $B/$v/wasm/bench.wasm bin/bench_pure.dart 2>&1 | grep -i error | head -3
  fi
done
cp /tmp/ld_pubspec.$$ pubspec.yaml; rm -f /tmp/ld_pubspec.$$
for r in $(seq $R); do for d in ${=DRS:-10 30}; do for v in $V; do for t in wasm js; do for l in Lucia LuciaLean; do
  out=$(QS="reps=10000&passes=1&drounds=$d${GC:+&gc=1}" python3 runner/run.py $B/$v/$t $l)
  echo "$v $t $l dr$d $(echo $out | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('%.3f'%[v for k,v in d.items() if k.startswith('dispose') and k.endswith('x_ms_med')][0])
except Exception: print('FAIL', t[:150].replace(chr(10),' '))")"
done; done; done; done; done | tee /dev/stderr | python3 -c "
import sys,collections
d=collections.OrderedDict()
for l in sys.stdin:
  p=l.split()
  if len(p)==5:
    try: d.setdefault(tuple(p[:4]),[]).append(float(p[4]))
    except: pass
for k,xs in sorted(d.items(), key=lambda t:(t[0][3],t[0][1],t[0][2],t[0][0])):
  s=sorted(xs); print('SUM %-8s %-5s %-10s %-5s min %.3f med %.3f max %.3f n=%d'%(k+(s[0],s[len(s)//2],s[-1],len(s))))
"
echo LD_FIN
