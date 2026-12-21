#!/bin/bash
# One library per process, whole run under the machine-wide bench lock.
export PATH=$HOME/Toolkit/flutter/bin:$PATH
L=/private/tmp/claude-502/s/987936340861/scratchpad/bench.lock
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L' EXIT
cd "$(dirname "$0")/.." || exit 1
for name in "$@"; do
  flutter test test/granular_rebuild_bench_test.dart ${DEFINES} --plain-name "$name" 2>&1 | grep -E "^GRAN|Some tests failed|Error|Exception" 
done
