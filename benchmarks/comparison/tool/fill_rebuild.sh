#!/bin/zsh
# usage: tool/fill_rebuild.sh <rotations>  rows 17/18, all 8 libraries: one flutter test process per ROT=0..n-1
cd "$(dirname $0)/.."; N=${1:-12}
for r in $(seq 0 $((N-1))); do
  flutter test --timeout 20m --dart-define=ROT=$r test/fill_rebuild_bench_test.dart 2>&1 | grep -E "^ROT|FAIL|rror|Expected|Actual" | sed "s/^/r$r /"
done
echo FIN
