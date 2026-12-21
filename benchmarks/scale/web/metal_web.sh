#!/bin/zsh
# usage: metal_web.sh <rounds> <MV values...>  builds wasm+js for each MV, runs interleaved with Provider
cd "$(dirname $0)"
mkdir -p out results
# built outside the mirrored tree: a concurrent sync from the work Mac deletes remote-only files under out/
O=${TMPDIR:-/tmp}/metal_web; mkdir -p $O
D=-Ddart.vm.product=true
rounds=$1; shift
for v in "$@"; do
  mkdir -p $O/mw$v $O/mj$v; cp out/wasm/index.html $O/mw$v/; cp out/js/index.html $O/mj$v/
  dart compile wasm -O2 $D -DMV=$v -o $O/mw$v/bench.wasm bin/bench_pure.dart 2>&1 | grep -i "error" | head -5
  dart compile js -O4 $D -DMV=$v -o $O/mj$v/bench.js bin/bench_pure.dart 2>&1 | grep -i "error" | head -5
  ls $O/mw$v/bench.wasm $O/mj$v/bench.js >/dev/null || echo "BUILD FAILED $v"
done
flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $O/fwasm >/dev/null 2>&1
flutter build web --release -O4 -t flutter_main/main.dart -o $O/fjs >/dev/null 2>&1
one(){ QS='reps=3000000&passes=100' python3 runner/run.py $O/$1 $2 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('%.2f %.2f'%(d['change_one_ms_med']*1e6/3e6,d['change_all_ms_med']*1e6/1e6))
except Exception: print('FAIL', t[:300].replace(chr(10),' '))"; }
for r in $(seq $rounds); do
  for v in "$@"; do echo "r$r wasm-MV$v $(one mw$v Lucia)"; done
  echo "r$r wasm-Provider $(one fwasm Provider)"
  for v in "$@"; do echo "r$r js-MV$v $(one mj$v Lucia)"; done
  echo "r$r js-Provider $(one fjs Provider)"
done
