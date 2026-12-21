#!/bin/zsh
# Re-measures the hidden-loss rows (base logging cost, counter rebuild, AOT
# plain update / list append). Waits for a quiet machine first.
# Run from benchmarks/comparison: zsh tool/hidden_rows_bench.sh
quiet() { for t in {1..120}; do l=$(sysctl -n vm.loadavg | awk '{print int($2)}'); (( l <= ${1:-8} )) && return; sleep 30; done; }
quiet; uptime
cd ../observe
for i in 1 2 3 4 5; do quiet; flutter test --no-pub bench/overhead_lucia_getx_test.dart 2>&1 | grep RESULT; done
cd ../comparison
uptime
dart compile exe tool/aot_core_bench.dart -o /tmp/aot_core_bench >/dev/null 2>&1 || echo "AOT compile failed"
for i in 1 2 3 4 5 6 7; do quiet; /tmp/aot_core_bench | sed 's/^/AOT /'; done
uptime
for r in 0 1 2 3 4 5 6 7 8; do quiet; flutter test --no-pub test/watch_rebuild_rotated_bench_test.dart --dart-define=ROT=$r 2>&1 | grep "^ROT"; done
uptime
