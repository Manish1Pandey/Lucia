#!/bin/zsh
# usage: tool/fill_rebuild_interleaved.sh <rounds> [cycles] [first ROT]  rows 17/18, precision
# method (test/fill_rebuild_interleaved_bench_test.dart): one flutter test process per round,
# ROT = first .. first+rounds-1 (split 42 rounds into parts to stay under the bench cap)
cd "$(dirname $0)/.."; N=${1:-42}; C=${2:-40}; S=${3:-0}
for r in $(seq $S $((S+N-1))); do
  flutter test --timeout 40m --dart-define=ROT=$r --dart-define=CYCLES=$C test/fill_rebuild_interleaved_bench_test.dart 2>&1 | grep -E "^ROT|^PASS|FAIL|rror|Expected|Actual" | sed "s/^/r$r /"
done
echo FIN
