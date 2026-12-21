#!/bin/zsh
# usage: tool/go.sh <aot rounds> "<aot variants>" <web rounds> "<web variants>"   (env FV = variant for the Flutter build, default last web variant)
# AOT metal bench (interleaved processes + CPU counters), then web: wasm + js of bench_pure per variant,
# one Flutter web build (Provider, ProviderEq, GetX, Lucia), interleaved page loads.
cd "$(dirname $0)/.."; H=$PWD; mkdir -p results
B=${TMPDIR:-/tmp}/setwin_go; rm -rf $B; mkdir -p $B; rsync -a --exclude results ./ $B/proj/
(cd $B/proj && flutter pub get >/dev/null 2>&1) || echo PUBGET FAIL
if [[ -n $2 ]]; then
  ( cd $B/proj/metal && tool/build.sh ${=2} >/dev/null && cp out/*.dis $H/results/ && COUNTERS=1 tool/bench.sh $1 "set_Lucia set_ChangeNotifier set_CNeq set_ValueNotifier create_Lucia create_ChangeNotifier create_ValueNotifier append_Lucia append_ChangeNotifier" ${=2} )
fi
[[ -z $4 ]] && exit 0
D=-Ddart.vm.product=true; export PAGE_TIMEOUT=60
cd $B/proj
for v in ${=4}; do
  rsync -a --delete v/$v/lib/ lucia_exp/lib/
  mkdir -p $B/w$v $B/j$v; cp out/wasm/index.html $B/w$v/; cp out/js/index.html $B/j$v/
  dart compile wasm -O2 $D -o $B/w$v/bench.wasm bin/bench_pure.dart 2>&1 | grep -i error | head -5
  dart compile js -O4 $D -o $B/j$v/bench.js bin/bench_pure.dart 2>&1 | grep -i error | head -5
done
FV=${FV:-${${=4}[-1]}}
rsync -a --delete v/$FV/lib/ lucia_exp/lib/
(flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $B/fwasm >/dev/null 2>&1 && flutter build web --release -O4 -t flutter_main/main.dart -o $B/fjs >/dev/null 2>&1) || echo "FLUTTER BUILD FAILED"
cd $H
one(){ QS="reps=${REPS:-3000000}&passes=${PASSES:-100}" python3 runner/run.py $B/$1 $2 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('%.2f %.2f create %.1f dispose %.1f'%(d['change_one_ms_med']*1e6/d['reps'],d['change_all_ms_med']*1e6/(d['passes']*10000),d['create_ms_med']*100,d['dispose_ms_med']*100))
except Exception: print('FAIL', t[:300].replace(chr(10),' '))"; }
for r in $(seq $3); do
  for t in w j; do
    for v in ${=4}; do echo "r$r $t-pure-Lucia-$v $(one $t$v Lucia)"; done
    for l in Provider ProviderEq ValueNotifier Lucia; do echo "r$r $t-flutter-$l $(one f$([[ $t == w ]] && echo wasm || echo js) $l)"; done
  done
done
echo FIN
