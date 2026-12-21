#!/bin/bash
export PATH=$HOME/Toolkit/flutter/bin:$PATH
L=/private/tmp/claude-502/s/987936340861/scratchpad/bench.lock
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L' EXIT
cd "$(dirname "$0")/.." || exit 1
flutter test test/change_only_bench_test.dart --dart-define=REPS=${REPS:-3000} 2>&1 | grep -E "^CHG|Error|failed"
