#!/bin/zsh
# usage: tool/all.sh <rounds> "<workloads>" <variant>...  build, then time + counters
set -e
tool/build.sh "${@:3}"
COUNTERS=1 tool/bench.sh "$@"
