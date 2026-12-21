#!/bin/zsh
# On the remote: start the flowboard server and keep the app running visibly on device $1
# (chrome / emulator-5554 / simulator UDID) for $3 seconds (default 600), API base $2.
source $HOME/lucia-bench/env.sh
DEV=$1; API=${2:-http://127.0.0.1:8099}; SECS=${3:-600}
FB=$LB/Desktop/Lucia/examples/flowboard
# a bench may have paused the device just before; wait until it is back
if [[ $DEV == emulator-* ]]; then
  for i in {1..90}; do [[ $(adb -s $DEV shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]] && break; sleep 2; done
elif [[ $DEV == *-*-*-*-* ]]; then xcrun simctl bootstatus $DEV -b >/dev/null 2>&1; fi; mkdir -p $LB/tmp; DB=$LB/tmp/flowboard_show_$$.db
(cd $FB/server && dart pub get >/dev/null 2>&1)
(cd $FB/server && exec dart run bin/server.dart --port 8099 --db $DB) > $LB/tmp/server_show_$$.log 2>&1 &
SP=$!
for i in {1..60}; do curl -s -o /dev/null http://127.0.0.1:8099/ && break; sleep 1; done
cd $FB/app
# open stdin keeps flutter run (and the Chrome it owns) alive for SECS
sleep $SECS | flutter run -d "$DEV" --dart-define=FLOWBOARD_API=$API &
FP=$!
trap 'kill $FP $SP 2>/dev/null; pkill -P $FP 2>/dev/null; pkill -P $SP 2>/dev/null; rm -f $DB*' EXIT INT TERM HUP
echo "[show] flowboard on $DEV for $SECS s"
for i in $(seq 1 $SECS); do kill -0 $FP 2>/dev/null || break; sleep 1; done
