#!/bin/zsh
# usage: tool/js_all.sh <rounds>   rows 21/22 for all 8 libraries, against the CURRENT packages/lucia/lib.
# Same method as tool/build.sh + tool/run.sh (fair method: listeners read the value, same
# libraries, same split, -O4), but on a copy in $TMPDIR whose lucia_snap/lib is the current
# packages/lucia/lib (leanweb's own lucia_snap is an older snapshot and is not touched), as
# tool/wasm_all.sh does for WebAssembly. Interleaved page loads, every library each round.
#   pure build    `dart compile js -O4`              Lucia, LuciaLean, signals, MobX, BLoC, Redux, Riverpod
#   Flutter build `flutter build web -O4`            Provider, ProviderEq, ValueNotifier, GetX, Lucia, LuciaLean
# env REPS / PASSES / REPS_SLOW / PASSES_SLOW as tool/run.sh.
cd "$(dirname $0)/.."; H=$PWD; R=${1:-5}
B=${TMPDIR:-/tmp}/leanweb_js; rm -rf $B; mkdir -p $B
rsync -a --exclude build --exclude .dart_tool ./ $B/proj/
rsync -a --delete $H/../../../packages/lucia/lib/ $B/proj/lucia_snap/lib/
echo "lucia lib sha1 $(cd $H/../../../packages/lucia/lib && find . -name '*.dart' | sort | xargs cat | shasum | cut -c1-12)"
export PATH=${FLUTTER_BIN:-$PATH} PAGE_TIMEOUT=120
D=-Ddart.vm.product=true
( cd $B/proj
  cp v/new/holders_pure.dart v/new/holders_flutter.dart lib/
  flutter pub get >/dev/null 2>&1 || { echo PUBGET FAIL; exit 1; }
  mkdir -p $B/j; cp out/js/index.html $B/j/index.html
  dart compile js -O4 $D -o $B/j/bench.js bin/bench_pure.dart 2>&1 | grep -iE "error" | head -5
  flutter build web --release -O4 -t flutter_main/main.dart -o $B/f 2>&1 | grep -E "rror|Built" | head -5
) || exit 1
ls $B/j/bench.js $B/f/main.dart.js >/dev/null || { echo BUILD FAILED; exit 1; }
one(){ local reps=${REPS:-1000000} passes=${PASSES:-100}
  [[ $2 == (BLoC|Redux|Riverpod) ]] && { reps=${REPS_SLOW:-100000}; passes=${PASSES_SLOW:-10}; }
  QS="reps=$reps&passes=$passes" python3 runner/run.py $B/$1 $2 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('one %.2f all %.2f sink %d'%(d['change_one_ms_med']*1e6/d['reps'],d['change_all_ms_med']*1e6/(d['passes']*10000),d['sink']!=0))
except Exception: print('FAIL', t[:300].replace(chr(10),' '))"; }
for r in $(seq $R); do
  for l in Lucia LuciaLean signals MobX BLoC Redux Riverpod; do echo "r$r js pure $l $(one j $l)"; done
  for l in Provider ProviderEq ValueNotifier GetX Lucia LuciaLean; do echo "r$r js flutter $l $(one f $l)"; done
done
echo FIN
