#!/bin/zsh
# usage: tool/vmgate.sh <rounds> <variants...>   VM (flutter test, JIT) rows 2-8 for Lucia only, one copy of
# lucia-comparison per variant with `lucia` overridden to v/<variant>; rounds interleave the variants.
cd "$(dirname $0)/.."; H=$PWD; C=$HOME/Desktop/Lucia/benchmarks/comparison
B=${TMPDIR:-/tmp}/setwin_vmgate; rm -rf $B; mkdir -p $B
R=$1; shift
for v in "$@"; do
  d=$B/c_$v; mkdir -p $d; rsync -a $C/lib $C/test $C/analysis_options.yaml $d/
  sed -e "s#path: \.\./lucia/packages/lucia\$#path: $H/v/$v#" -e "s#path: \.\./lucia/#path: $HOME/Desktop/Lucia/#" $C/pubspec.yaml > $d/pubspec.yaml
  (cd $d && flutter pub get >/dev/null 2>&1) || echo "PUBGET FAIL $v"
  grep -A1 "^  lucia:" $d/pubspec.yaml | tail -1
done
for r in $(seq $R); do for v in "$@"; do
  cd $B/c_$v
  flutter test test/core_bench_test.dart --plain-name 'Lucia:' 2>&1 | grep -o "CORE .*" | sed "s/^/r$r $v /"
  flutter test test/collections_bench_test.dart --plain-name 'Lucia:' 2>&1 | grep -o "COLL .*" | sed "s/^/r$r $v /"
  flutter test test/scale_bench_test.dart --plain-name 'Lucia: scale ops' 2>&1 | grep -o "SCALE_OPS .*" | sed "s/^/r$r $v /"
done; done
echo VMGATE_FIN
