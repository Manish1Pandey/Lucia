#!/bin/bash
# Profile-mode device bench with the phone log captured alongside, so the
# per-round LUCIA_BENCH lines survive a dropped USB link.
# Usage: tool/run_device.sh <adb-id> <name>
set -u
ID=$1; NAME=$2
cd "$(dirname "$0")/.."
mkdir -p results
adb -s "$ID" logcat -c
adb -s "$ID" logcat -G 16M >/dev/null 2>&1
( while true; do adb -s "$ID" wait-for-device; adb -s "$ID" logcat -v raw -s flutter:I >> "results/device_${NAME}.log"; sleep 1; done ) &
LOGGER=$!
flutter drive --profile -d "$ID" --driver=test_driver/perf_driver.dart \
  --target=integration_test/device_bench_test.dart --dart-define=DEVICE="$NAME"
CODE=$?
kill $LOGGER 2>/dev/null; pkill -f "adb -s $ID logcat -v raw" 2>/dev/null
exit $CODE
