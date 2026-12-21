#!/bin/zsh
cd "$(dirname $0)"
LOCK=/private/tmp/claude-502/s/987936340861/scratchpad/bench.lock
until mkdir $LOCK 2>/dev/null; do sleep 5; done; trap 'rmdir $LOCK' EXIT
./build.sh > build.log 2>&1
export PATH=$HOME/Toolkit/flutter/bin:$PATH
dart compile js -O4 --no-minify -o out/js_debug/bench.js bin/bench_pure.dart > /dev/null 2>&1
LOOPS=5 runner/all.sh > all.log 2>&1
for target in js wasm; do for lib in Lucia Riverpod BLoC MobX signals Redux; do
  for n in 1 2 3; do echo "$target $lib $(QS='reps=2000000&passes=100' node runner/run.mjs out/$target $lib)" >> results/mag.txt; done; done; done
for target in fjs fwasm; do for lib in GetX Provider Lucia; do
  for n in 1 2 3; do echo "$target $lib $(QS='reps=2000000&passes=100' node runner/run.mjs out/$target $lib)" >> results/mag.txt; done; done; done
for q in "" "log=info" "log=trace" "log=tracesink"; do for n in 1 2 3; do echo "debugjs[$q] $(QS="$q" node runner/run.mjs out/js_debug Lucia)" >> results/debug_js.txt; done; done
echo ALLDONE >> all.log
