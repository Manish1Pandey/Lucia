#!/bin/zsh
# usage: tool/wasm_all.sh <rounds>   rows 25/26 for all 8 libraries (fill 2026-12-21).
# The method of rows 21/22 (tool/build.sh + tool/run.sh: fair method, listeners read the
# value, same libraries, same split), compiled to WebAssembly instead of JS:
#   pure build   `dart compile wasm -O2`            Lucia, LuciaLean, signals, MobX, BLoC, Redux, Riverpod
#   Flutter build `flutter build web --wasm -O2`     Provider, ProviderEq, ValueNotifier, GetX, Lucia, LuciaLean
# Works on a copy in $TMPDIR whose lucia_snap/lib is the current packages/lucia/lib
# (leanweb's own snapshot is not touched). Interleaved page loads, every library each round.
# env REPS / PASSES / REPS_SLOW / PASSES_SLOW as tool/run.sh.
cd "$(dirname $0)/.."; H=$PWD; R=${1:-5}
B=${TMPDIR:-/tmp}/leanweb_wasm; rm -rf $B; mkdir -p $B
rsync -a --exclude build --exclude .dart_tool ./ $B/proj/
rsync -a --delete $H/../../../packages/lucia/lib/ $B/proj/lucia_snap/lib/
echo "lucia lib sha1 $(cd $H/../../../packages/lucia/lib && find . -name '*.dart' | sort | xargs cat | shasum | cut -c1-12)"
export PATH=${FLUTTER_BIN:-$PATH} PAGE_TIMEOUT=120
D=-Ddart.vm.product=true
WASM_INDEX=$H/../wasmwin/out/wasm/index.html
( cd $B/proj
  cp v/new/holders_pure.dart v/new/holders_flutter.dart lib/
  flutter pub get >/dev/null 2>&1 || { echo PUBGET FAIL; exit 1; }
  mkdir -p $B/w; cp $WASM_INDEX $B/w/index.html
  dart compile wasm -O2 $D -o $B/w/bench.wasm bin/bench_pure.dart 2>&1 | grep -iE "error" | head -5
  flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $B/fw 2>&1 | grep -E "rror|Built" | head -5
) || exit 1
ls $B/w/bench.wasm $B/fw/main.dart.wasm >/dev/null || { echo BUILD FAILED; exit 1; }
one(){ local reps=${REPS:-1000000} passes=${PASSES:-100}
  [[ $2 == (BLoC|Redux|Riverpod) ]] && { reps=${REPS_SLOW:-100000}; passes=${PASSES_SLOW:-10}; }
  QS="reps=$reps&passes=$passes" python3 runner/run.py $B/$1 $2 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('one %.2f all %.2f sink %d'%(d['change_one_ms_med']*1e6/d['reps'],d['change_all_ms_med']*1e6/(d['passes']*10000),d['sink']!=0))
except Exception: print('FAIL', t[:300].replace(chr(10),' '))"; }
for r in $(seq $R); do
  for l in Lucia LuciaLean signals MobX BLoC Redux Riverpod; do echo "r$r wasm pure $l $(one w $l)"; done
  for l in Provider ProviderEq ValueNotifier GetX Lucia LuciaLean; do echo "r$r wasm flutter $l $(one fw $l)"; done
done
echo FIN
