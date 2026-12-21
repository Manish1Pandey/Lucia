#!/bin/zsh
# Row 7 bisect bench: interleaved rounds; each variant: core order, Lucia-only order, derived-only.
# usage: bench.sh <rounds> <variant...>   ("REAL" = the real lucia-comparison core_bench_test on the mirrored packages/lucia)
set -u
cd ${0:A:h}/..; ROOT=$PWD
R=$1; shift
for v in "$@"; do [[ $v == REAL ]] || ({ cd v_$v/bench 2>/dev/null || cd v_$v; } && flutter pub get --offline >/dev/null 2>&1 || echo "$v PUBGET FAIL"); done
for i in $(seq 1 $R); do
  for v in "$@"; do
    if [[ $v == REAL ]]; then
      (cd ${REALDIR:-$HOME/lucia-bench/Desktop/Lucia/benchmarks/comparison} && flutter test test/core_bench_test.dart 2>&1 | grep -aE '^CORE (plain|derived) Lucia|Some tests failed|Error: ' | sed "s/^/R$i REAL /")
      continue
    fi
    if [[ $v == cmp ]]; then
      for t in core_bench_test derived_only_test; do
        (cd v_cmp && flutter test test/$t.dart 2>&1 | grep -aE '^(CORE|DONLY) [a-z]+ Lucia |Some tests failed|Error: ' | sed "s/^/R$i cmp /")
      done
      continue
    fi
    for t in ${=${TESTS:-core_test lucia_only_test derived_only_test}}; do
      (cd v_$v/bench && flutter test test/$t.dart 2>&1 | grep -aE '^(CORE|LONLY|DONLY) [a-z]+ Lucia |^CORE derived signals|Some tests failed|Error: ' | sed "s/^/R$i $v /")
    done
  done
  uptime
done
