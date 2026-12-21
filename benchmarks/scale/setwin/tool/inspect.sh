#!/bin/zsh
# usage: tool/inspect.sh "<aot variants>" "<wasm variants>"
# AOT: metal/tool/build.sh -> results/<v>.dis (hot functions); wasm: named build + wasm-opt --print -> results/wat_<v>.txt
cd "$(dirname $0)/.."; H=$PWD; mkdir -p results
B=${TMPDIR:-/tmp}/setwin_insp; rm -rf $B; mkdir -p $B; rsync -a --exclude results ./ $B/proj/
if [[ -n $1 ]]; then (cd $B/proj/metal && tool/build.sh ${=1} && cp out/*.dis $H/results/); fi
WO=$(dirname $(dirname $(readlink -f $(which dart))))/bin/utils/wasm-opt
[[ -x $WO ]] || WO=$(find $(dirname $(dirname $(dirname $(readlink -f $(which dart))))) -name wasm-opt -type f 2>/dev/null | head -1)
fx(){ awk 'BEGIN{n=split("LuciaHolders.set ProviderHolders.set _ScaleModel.set ChangeNotifier.notifyListeners Cell.set _IntCell.set _IntCell._setInt _IntCell._setIntSlow _callListener _Base._notifyUnbatched tick0",F," ")}
  /^ \(func /{p=0; for(i=1;i<=n;i++){ if (index($0,"(func $"F[i]" ")||index($0,"(func $"F[i]"(")) p=1 } }
  p{print}' $1 | head -1500; }
cd $B/proj; flutter pub get >/dev/null 2>&1 || echo PUBGET FAIL
for v in ${=2}; do
  rsync -a --delete v/$v/lib/ lucia_exp/lib/
  mkdir -p $B/n$v
  dart compile wasm -O2 -Ddart.vm.product=true --no-strip-wasm -o $B/n$v/bench.wasm bin/bench_pure.dart 2>&1 | grep -iv "^info\|compiled\|^Generated" | head -5
  $WO -all $B/n$v/bench.wasm --print > $B/wat_$v.wat 2>/dev/null
  fx $B/wat_$v.wat > $H/results/wat_$v.txt; echo "wasm $v: $(wc -c < $B/n$v/bench.wasm) B, wat $(wc -l < $H/results/wat_$v.txt) lines"
done
