#!/bin/zsh
# Rows 46/47 fill (2026-12-21): current Lucia, riverpod+logging, mobx, signals, redux,
# each in its own AOT process, processes alternated: [procs] x [rounds] paired rounds.
cd "$(dirname "$0")"
procs=${1:-5}; rounds=${2:-21}
{ dart pub get --offline >/dev/null 2>&1 || dart pub get >/dev/null; } && dart compile exe bin/bench.dart -o build_bench_fill >/dev/null || exit 1
for p in $(seq $procs); do
  for s in lucia riverpod mobx signals redux; do ./build_bench_fill $s $rounds; done
done
