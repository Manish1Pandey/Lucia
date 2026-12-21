#!/bin/zsh
# usage: bench.sh <rounds> <variants...>  (variant = dir under v/, or v0 = lucia_exp as is)
# Copies the project to $TMPDIR (a concurrent sync rewrites the mirrored tree), builds each variant
# (wasm + js, product define), dumps wat for the wasm builds, builds Provider once, runs interleaved rounds.
cd "$(dirname $0)"
B=${TMPDIR:-/tmp}/wasmwin; rm -rf $B; mkdir -p $B; rsync -a --exclude out ./ $B/proj/
WO=$(dirname $(dirname $(readlink -f $(which dart))))/bin/utils/wasm-opt
[[ -x $WO ]] || WO=$(find $(dirname $(dirname $(dirname $(readlink -f $(which dart))))) -name wasm-opt -type f 2>/dev/null | head -1)
echo "wasm-opt: $WO"
D=-Ddart.vm.product=true; export PAGE_TIMEOUT=40
rounds=$1; shift
# print the hot functions (and anything they call by name) from a wat file
fx(){ awk 'BEGIN{n=split("LuciaHolders.set ProviderHolders.set _ScaleModel.set ChangeNotifier.notifyListeners Cell.set _IntCell.set _IntCell._setInt _callListener _Base._notifyUnbatched tick0",F," ")}
  /^ \(func /{p=0; for(i=1;i<=n;i++){ if (index($0,"(func $"F[i]" ")||index($0,"(func $"F[i]"(")) p=1 } }
  p{print}' $1 | head -1500; }
cd $B/proj
for v in "$@"; do
  rsync -a --delete v/$v/lib/ lucia_exp/lib/
  mkdir -p $B/w$v $B/j$v $B/n$v; cp $OLDPWD/out/wasm/index.html $B/w$v/; cp $OLDPWD/out/js/index.html $B/j$v/
  dart compile wasm -O2 $D -o $B/w$v/bench.wasm bin/bench_pure.dart 2>&1 | grep -i error | head -5
  dart compile js -O4 $D -o $B/j$v/bench.js bin/bench_pure.dart 2>&1 | grep -i error | head -5
  dart compile wasm -O2 $D --no-strip-wasm -o $B/n$v/bench.wasm bin/bench_pure.dart >/dev/null 2>&1
  $WO -all $B/n$v/bench.wasm --print > $B/wat_$v.wat 2>/dev/null
  ls $B/w$v/bench.wasm $B/j$v/bench.js >/dev/null || echo "BUILD FAILED $v"
  mkdir -p $OLDPWD/results; fx $B/wat_$v.wat > $OLDPWD/results/wat_$v.txt
done
cd $OLDPWD
rsync -a --delete lucia_exp/lib/ $B/proj/lucia_exp/lib/
if [[ -z $NOPROV ]]; then
  [[ -n $SKIPWAT ]] || (cd $B/proj && flutter build web --release --wasm -O2 --no-strip-wasm -t flutter_main/main.dart -o $B/fwasmn >/dev/null 2>&1; $WO -all $B/fwasmn/main.dart.wasm --print 2>/dev/null > $B/wat_prov.wat; fx $B/wat_prov.wat > $OLDPWD/results/wat_provider.txt)
  (cd $B/proj && flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $B/fwasm >/dev/null 2>&1 && flutter build web --release -O4 -t flutter_main/main.dart -o $B/fjs >/dev/null 2>&1) || echo "FLUTTER BUILD FAILED"
fi
one(){ QS='reps=3000000&passes=100' python3 runner/run.py $B/$1 $2 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('%.2f %.2f'%(d['change_one_ms_med']*1e6/3e6,d['change_all_ms_med']*1e6/1e6))
except Exception: print('FAIL', t[:300].replace(chr(10),' '))"; }
for r in $(seq $rounds); do
  for v in "$@"; do for l in ${=LIBS:-Lucia}; do echo "r$r wasm-$v-$l $(one w$v $l)"; done; done
  [[ -z $NOPROV ]] && echo "r$r wasm-Provider $(one fwasm Provider)"
  for v in "$@"; do for l in ${=LIBS:-Lucia}; do echo "r$r js-$v-$l $(one j$v $l)"; done; done
  [[ -z $NOPROV ]] && echo "r$r js-Provider $(one fjs Provider)"
done
echo FIN
