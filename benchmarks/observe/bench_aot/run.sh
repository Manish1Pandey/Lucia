#!/bin/zsh
# Builds the AOT bench (current Lucia, and in before/ the Lucia from before
# 2026-12-19's observability changes) and runs each library in its own
# process, alternating processes: [procs] x [rounds] paired rounds.
cd "$(dirname "$0")"
procs=${1:-5}; rounds=${2:-21}
for d in . before; do
  (cd $d && { dart pub get --offline >/dev/null 2>&1 || dart pub get >/dev/null; } && dart compile exe bin/bench.dart -o build_bench >/dev/null) || exit 1
done
for p in $(seq $procs); do
  for s in lucia riverpod riverpod_nofmt; do ./build_bench $s $rounds; done
  before/build_bench lucia $rounds | sed 's/^lucia/lucia_before/'
done
