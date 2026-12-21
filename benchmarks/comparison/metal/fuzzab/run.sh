#!/bin/zsh
# usage (from metal/fuzzab): ./run.sh <rounds>   builds AOT exes for variants base (lucia before the 2026-12-19 fuzz fix) and fix (after),
# then runs every workload interleaved (AOT, then JIT), one process per measurement; prints min per variant.
set -e
F=$PWD
W=${TMPDIR:-/tmp}/fuzzab_build
rounds=${1:-7}
for v in base fix; do
  d=$W/$v; rm -rf $d; mkdir -p $d/bin; cp bin/d.dart $d/bin/d.dart
  printf 'name: fab_%s\npublish_to: none\nenvironment:\n  sdk: ^3.14.0\ndependencies:\n  lucia:\n    path: %s\n' $v $F/variants/$v > $d/pubspec.yaml
  (cd $d && (dart pub get --offline >/dev/null 2>&1 || dart pub get >/dev/null) && dart compile exe bin/d.dart -o exe >/dev/null)
done
for mode in aot jit; do
  for r in $(seq $rounds); do
    for w in set derived chain; do for v in base fix; do
      if [ $mode = aot ]; then out=$($W/$v/exe $w); else out=$(cd $W/$v && dart run bin/d.dart $w 2>/dev/null | tail -1); fi
      echo "$mode $v $out"
    done; done
  done
done | awk '{k=$1" "$3" "$2; if(!(k in m)||$4<m[k])m[k]=$4; a[k]=a[k]" "$4} END{for(k in m)print k": min "m[k]"   all:"a[k]}' | sort
