#!/bin/zsh
# usage: tool/r27.sh <rounds> [skipbuild]
# Row 27 (WASM dispose) + rows 20/23/24 context: builds pure dart2wasm/dart2js and Flutter web
# wasm/JS of the same harness (current packages/lucia copy in snapshot/lucia, with the opt-in
# LeanIntCell as 'LuciaLean'), then runs interleaved rounds: every round loads every
# library once, each in a fresh headless Chrome, start position rotated by one per round.
# Prints one line per page load: round target lib dispose10x_med create_med (ms).
cd "$(dirname $0)/.."; B=$PWD/build/r27; R=${1:-5}
export PATH=${FLUTTER_BIN:-$PATH} PAGE_TIMEOUT=180
if [[ $2 != skipbuild ]]; then
  rm -rf $B; mkdir -p $B/js $B/wasm
  flutter pub get >/dev/null 2>&1 || { echo PUBGET FAIL; exit 1; }
  D=-Ddart.vm.product=true
  cp tpl/js/index.html $B/js/; cp tpl/wasm/index.html $B/wasm/
  dart compile js -O4 $D -o $B/js/bench.js bin/bench_pure.dart 2>&1 | grep -i error | head -5
  dart compile wasm -O2 $D -o $B/wasm/bench.wasm bin/bench_pure.dart 2>&1 | grep -i error | head -5
  flutter build web --release -O4 -t flutter_main/main.dart -o $B/fjs 2>&1 | grep -E "rror|Built" | head -5
  flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $B/fwasm 2>&1 | grep -E "rror|Built" | head -5
fi
jobs=(${=JOBS:-wasm:Lucia wasm:LuciaLean wasm:signals wasm:MobX fwasm:Provider fwasm:GetX fwasm:Lucia fwasm:LuciaLean
      js:Lucia js:LuciaLean fjs:Provider fjs:Lucia fjs:LuciaLean})
n=${#jobs}
for r in $(seq $R); do
  for k in $(seq 0 $((n-1))); do
    j=${jobs[$(( (k + r - 1) % n + 1 ))]}; t=${j%%:*}; l=${j#*:}
    out=$(QS="reps=10000&passes=1&drounds=${DR:-10}${GC:+&gc=1}" python3 runner/run.py $B/$t $l)
    echo "r$r $t $l $(echo $out | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('dispose10x %.3f create %.3f one %.3f all %.3f'%(d['dispose%sx_ms_med'%d.get('_dr','')] if False else [v for k,v in d.items() if k.startswith('dispose') and k.endswith('x_ms_med')][0],d['create_ms_med'],d['change_one_ms_med'],d['change_all_ms_med']))
except Exception: print('FAIL', t[:200].replace(chr(10),' '))")"
  done
done
echo FIN
