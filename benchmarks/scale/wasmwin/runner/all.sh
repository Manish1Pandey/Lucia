#!/bin/zsh
# Run everything, each page load in its own fresh Chrome. Hold the bench lock outside.
cd "$(dirname $0)/.."
mkdir -p results
LOOPS=${LOOPS:-3}
for target in js wasm; do for lib in Lucia Riverpod BLoC MobX signals Redux; do
  for n in $(seq $LOOPS); do echo "$target $lib $(python3 runner/run.py out/$target $lib)" >> results/raw.txt; done
done; done
for target in fjs fwasm; do for lib in GetX Provider Lucia; do
  for n in $(seq $LOOPS); do echo "$target $lib $(python3 runner/run.py out/$target $lib)" >> results/raw.txt; done
done; done
