#!/bin/zsh
# usage: wat.sh <WV> : compile wasm with names for variant WV, print wat of hot functions to $TMPDIR/wasmwin/wat<WV>.wat
cd "$(dirname $0)"
O=${TMPDIR:-/tmp}/wasmwin; mkdir -p $O/n$1
dart compile wasm -O2 -Ddart.vm.product=true -DWV=$1 --no-strip-wasm -o $O/n$1/bench.wasm bin/bench_pure.dart 2>&1 | grep -iv "^info\|compiled" | head
WO=$(dirname $(dirname $(readlink -f $(which dart))))/bin/utils/wasm-opt
ls $WO || WO=$(find $(dirname $(dirname $(readlink -f $(which dart)))) -name wasm-opt | head -1)
$WO --enable-gc --enable-reference-types --enable-exception-handling --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext --enable-multivalue --enable-strings --enable-tail-call -all $O/n$1/bench.wasm --print > $O/wat$1.wat 2>$O/watErr$1.txt
wc -l $O/wat$1.wat; head -3 $O/watErr$1.txt
for f in "$@[2,-1]"; do echo "=== $f"; awk -v f="$f" 'index($0,"(func $"f)==2+index($0,"(func")-2 && index($0,"(func $"f) {p=1} p{print; n++} p&&/^ \)$/{p=0; print "----"} n>400{exit}' $O/wat$1.wat; done
