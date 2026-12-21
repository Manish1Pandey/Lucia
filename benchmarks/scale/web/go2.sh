#!/bin/zsh
cd "$(dirname $0)"
LOCK=/private/tmp/claude-502/s/987936340861/scratchpad/bench.lock
until mkdir $LOCK 2>/dev/null; do sleep 5; done; trap 'rmdir $LOCK' EXIT
./build.sh > build.log 2>&1
rm -f results/raw.txt; LOOPS=5 runner/all.sh > all.log 2>&1
# magnified: 2,000,000 sets on one store, 100 passes over 10,000 stores
for target in js wasm; do for lib in Lucia Riverpod BLoC MobX signals Redux; do
  for n in 1 2 3; do echo "$target $lib $(QS='reps=2000000&passes=100' node runner/run.mjs out/$target $lib)" >> results/mag.txt; done; done; done
for target in fjs fwasm; do for lib in GetX Provider Lucia; do
  for n in 1 2 3; do echo "$target $lib $(QS='reps=2000000&passes=100' node runner/run.mjs out/$target $lib)" >> results/mag.txt; done; done; done
echo ALLDONE >> all.log
