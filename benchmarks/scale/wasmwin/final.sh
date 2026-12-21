#!/bin/zsh
# Final table: pre (before this work) vs post (current packages/lucia) vs every rival, web magnified.
cd "$(dirname $0)"; mkdir -p results
B=${TMPDIR:-/tmp}/wasmwin_final; rm -rf $B; mkdir -p $B; rsync -a --exclude out ./ $B/proj/
export PAGE_TIMEOUT=90; D=-Ddart.vm.product=true; H=$PWD
cd $B/proj
for v in pre post; do
  rsync -a --delete v/$v/lib/ lucia_exp/lib/
  mkdir -p $B/w$v $B/j$v; cp $H/out/wasm/index.html $B/w$v/; cp $H/out/js/index.html $B/j$v/
  dart compile wasm -O2 $D -o $B/w$v/bench.wasm bin/bench_pure.dart 2>&1 | grep -i error | head -3
  dart compile js -O4 $D -o $B/j$v/bench.js bin/bench_pure.dart 2>&1 | grep -i error | head -3
done
flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $B/fwasm >/dev/null 2>&1 || echo FWASM FAIL
flutter build web --release -O4 -t flutter_main/main.dart -o $B/fjs >/dev/null 2>&1 || echo FJS FAIL
cd $H
one(){ QS='reps=1000000&passes=30' python3 runner/run.py $B/$1 $2 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('%.2f %.2f'%(d['change_one_ms_med']*1e6/1e6,d['change_all_ms_med']*1e6/3e5))
except Exception: print('FAIL', t[:200].replace(chr(10),' '))"; }
for r in 1 2 3; do
  for t in w j; do
    for v in pre post; do echo "r$r $t Lucia-$v $(one $t$v Lucia)"; done
    for l in Riverpod BLoC MobX signals Redux; do echo "r$r $t $l $(one ${t}post $l)"; done
    for l in GetX Provider; do echo "r$r $t $l $(one f$([[ $t == w ]] && echo wasm || echo js) $l)"; done
  done
done | tee results/final.txt
echo FIN
