#!/bin/zsh
# Row 11 precision method (test/frame_interleaved_bench_test.dart): one process per round, all
# shops interleaved inside it. usage: tool/frame_interleaved.sh <rounds> [cycles] [first ROT]
# prints "r<round> FRAME <lib> <us>". Does not touch results/scenario.json.
cd "$(dirname $0)/.."; N=${1:-10}; C=${2:-30}; S=${3:-0}
for r in $(seq $S $((S+N-1))); do
  flutter test --timeout 40m --dart-define=ROT=$r --dart-define=CYCLES=$C test/frame_interleaved_bench_test.dart 2>&1 | grep -E "^FRAME|^PASS|FAIL|rror|Expected|Actual" | sed "s/^/r$r /"
done
echo FIN
