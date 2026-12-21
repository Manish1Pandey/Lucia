#!/bin/zsh
# usage: tool/lean_exp.sh <rounds> <variants...>   metal_lean set/set2 workloads per lib variant, interleaved + counters
cd "$(dirname $0)/.."; R=$1; shift
[[ -z $DART_SDK && -d /Users/Development/flutter ]] && export DART_SDK=/Users/Development/flutter/bin/cache/dart-sdk
export DART_SDK=${DART_SDK:-$(dirname $(dirname $(which flutter)))/bin/cache/dart-sdk}
(cd metal_lean && tool/build.sh "$@") || exit 1
cd metal_lean && COUNTERS=1 tool/bench.sh $R "${WL:-set_LuciaLean set_LuciaLeanAlways set2_LuciaLean set2_LuciaLeanAlways set_ChangeNotifier set2_ChangeNotifier create_LuciaLean}" "$@"
echo EXP_FIN
