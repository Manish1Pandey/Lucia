#!/bin/zsh
# build x, bench create/append rows (Int rows on x only)
export DART_SDK=$HOME/Toolkit/flutter/bin/cache/dart-sdk
cd ~/Desktop/Lucia/benchmarks/scale/core2
tool/build.sh x || exit 1
COUNTERS=1 tool/bench.sh ${R:-5} "create_Lucia create_LuciaInt create_ChangeNotifier append_Lucia append_LuciaInt append_ChangeNotifier" x
