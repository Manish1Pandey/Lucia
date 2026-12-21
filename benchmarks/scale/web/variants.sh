#!/bin/zsh
# Runs on the bench Mac, under the remote bench lock. Builds variants, then interleaved rounds.
cd "$(dirname $0)"
mkdir -p out results
D=-Ddart.vm.product=true
for v in 0 4 5 6; do mkdir -p out/wv$v; cp out/wasm/index.html out/wv$v/; dart compile wasm -O2 $D -DLV=$v -o out/wv$v/bench.wasm bin/bench_pure.dart >/dev/null 2>&1; done
for g in 0 1 2; do mkdir -p out/jg$g out/wg$g; cp out/js/index.html out/jg$g/; cp out/wasm/index.html out/wg$g/
  dart compile js -O4 $D -DLG=$g -o out/jg$g/bench.js bin/bench_pure.dart >/dev/null 2>&1
  dart compile wasm -O2 $D -DLG=$g -DLV=0 -o out/wg$g/bench.wasm bin/bench_pure.dart >/dev/null 2>&1; done
# Provider (flutter build), same machine
flutter build web --release -O4 -t flutter_main/main.dart -o $PWD/out/fjs >/dev/null 2>&1
flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $PWD/out/fwasm >/dev/null 2>&1
one(){ QS='reps=3000000&passes=100' python3 runner/run.py out/$1 $2 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('%.2f %.2f'%(d['change_one_ms_med']*1e6/3e6,d['change_all_ms_med']*1e6/1e6))
except Exception: print('FAIL', t[:300].replace(chr(10),' '))"; }
for r in 1 2 3 4; do
  echo "r$r wasm-LV0 $(one wv0 Lucia)"; echo "r$r wasm-LV4 $(one wv4 Lucia)"; echo "r$r wasm-LV5 $(one wv5 Lucia)"; echo "r$r wasm-LV6 $(one wv6 Lucia)"
  echo "r$r wasm-LG0 $(one wg0 Lucia)"; echo "r$r wasm-LG1 $(one wg1 Lucia)"; echo "r$r wasm-LG2 $(one wg2 Lucia)"
  echo "r$r wasm-Provider $(one fwasm Provider)"
  echo "r$r js-LG0 $(one jg0 Lucia)"; echo "r$r js-LG1 $(one jg1 Lucia)"; echo "r$r js-LG2 $(one jg2 Lucia)"
  echo "r$r js-Provider $(one fjs Provider)"
done > results/variants.txt
echo FIN >> results/variants.txt
