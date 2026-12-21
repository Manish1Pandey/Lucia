#!/bin/zsh
# usage: tool/tiesweep_rebuild.sh <rotations>  rows 17/18: one flutter test process per ROT=0..n-1
cd "$(dirname $0)/.."; N=${1:-12}
for r in $(seq 0 $((N-1))); do
  flutter test --timeout 15m --dart-define=ROT=$r test/tiesweep_rebuild_bench_test.dart 2>&1 | grep -E "^ROT|FAIL|rror" | sed "s/^/r$r /"
done
echo FIN
