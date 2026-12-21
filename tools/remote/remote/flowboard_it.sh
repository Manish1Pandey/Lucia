#!/bin/zsh
# On the remote: start the flowboard server on a temp DB, run the app integration
# test on device $1 with API base $2 (default http://127.0.0.1:8099), stop the server.
# Extra args are passed to `flutter test`.
source $HOME/lucia-bench/env.sh
DEV=$1; API=${2:-http://127.0.0.1:8099}; shift $(( $# < 2 ? $# : 2 ))
FB=$LB/Desktop/Lucia/examples/flowboard
# a bench may have paused the device just before; wait until it is back
if [[ $DEV == emulator-* ]]; then
  for i in {1..90}; do [[ $(adb -s $DEV shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]] && break; sleep 2; done
elif [[ $DEV == *-*-*-*-* ]]; then xcrun simctl bootstatus $DEV -b >/dev/null 2>&1; fi
mkdir -p $LB/tmp; DB=$LB/tmp/flowboard_$$.db
(cd $FB/server && dart pub get >/dev/null 2>&1)
(cd $FB/server && exec dart run bin/server.dart --port 8099 --db $DB) > $LB/tmp/server_$$.log 2>&1 &
SP=$!
trap 'kill $SP 2>/dev/null; pkill -P $SP 2>/dev/null; rm -f $DB*' EXIT INT TERM HUP
for i in {1..60}; do curl -s -o /dev/null http://127.0.0.1:8099/ && break; sleep 1; done
cd $FB/app && flutter test integration_test/app_test.dart -d "$DEV" --dart-define=FLOWBOARD_API=$API "$@"
