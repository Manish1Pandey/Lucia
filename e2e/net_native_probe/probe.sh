#!/bin/zsh
# Runs the probe app on device $1 and prints its NATIVE_E2E lines.
#   ./probe.sh <device id> [--debug|--profile]
[[ -f $HOME/lucia-bench/env.sh ]] && source $HOME/lucia-bench/env.sh
cd ${0:A:h}
DEV=$1; MODE=${2:---debug}
LOG=${TMPDIR:-/tmp}/net_native_probe_$$.log
if [[ $DEV == *-*-*-*-* ]]; then xcrun simctl bootstatus $DEV -b >/dev/null 2>&1; fi
flutter run -d $DEV $MODE --no-hot > $LOG 2>&1 &
P=$!
for i in {1..900}; do
  grep -q 'NATIVE_E2E DONE' $LOG && break
  kill -0 $P 2>/dev/null || break
  sleep 1
done
sleep 2
kill $P 2>/dev/null; sleep 1; kill -9 $P 2>/dev/null
grep -E 'NATIVE_E2E|Error|error:' $LOG | head -60
grep -q 'NATIVE_E2E DONE pass=[0-9]* fail=0' $LOG
