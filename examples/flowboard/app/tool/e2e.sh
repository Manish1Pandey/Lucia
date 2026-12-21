#!/bin/zsh
# On the test host: start the Flowboard server on a temp DB and a free port,
# run `flutter test` with the app pointed at it, stop the server.
#   tool/e2e.sh <device> <host the device uses for this machine> <flutter test args...>
#   tool/e2e.sh emulator-5554 10.0.2.2 integration_test/e2e_test.dart
[[ -f $HOME/lucia-bench/env.sh ]] && source $HOME/lucia-bench/env.sh
DEV=$1; HOST=$2; shift 2
APP=${0:A:h}/..; SERVER=$APP/../server
PORT=$(( 19100 + RANDOM % 800 ))
while lsof -iTCP:$PORT -sTCP:LISTEN >/dev/null 2>&1; do PORT=$(( PORT + 1 )); done
DB=${TMPDIR:-/tmp}/flowboard_e2e_$PORT.db
(cd $SERVER && dart pub get >/dev/null 2>&1)
# A phone that reaches this Mac over the network (an iPhone) needs the
# server on every interface; otherwise it stays on loopback.
BIND=127.0.0.1; [[ $HOST != 127.0.0.1 ]] && BIND=0.0.0.0
(cd $SERVER && exec dart run bin/server.dart --port $PORT --db $DB --host $BIND) > ${TMPDIR:-/tmp}/flowboard_e2e_$PORT.log 2>&1 &
SP=$!
trap 'kill $SP 2>/dev/null; pkill -P $SP 2>/dev/null; rm -f $DB*' EXIT INT TERM HUP
for i in {1..90}; do curl -s -o /dev/null http://127.0.0.1:$PORT/ && break; sleep 1; done
echo "[e2e] flowboard server :$PORT, app uses http://$HOST:$PORT"
if [[ $DEV == emulator-* ]]; then
  for i in {1..90}; do [[ $(adb -s $DEV shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]] && break; sleep 2; done
elif [[ $DEV == *-*-*-*-* ]]; then xcrun simctl bootstatus $DEV -b >/dev/null 2>&1
elif [[ $HOST == 127.0.0.1 ]] && adb -s $DEV get-state >/dev/null 2>&1; then
  # A USB Android phone reaches this machine's loopback server through an
  # adb tunnel, so the server never has to listen on the network.
  adb -s $DEV reverse tcp:$PORT tcp:$PORT >/dev/null
  trap 'adb -s $DEV reverse --remove tcp:$PORT >/dev/null 2>&1; kill $SP 2>/dev/null; pkill -P $SP 2>/dev/null; rm -f $DB*' EXIT INT TERM HUP
fi
cd $APP
RC=0
for target in "$@"; do
  case $target in
    -*) continue;;
  esac
  echo "[e2e] ==== $target"
  # A restart's part A keeps the app installed: `flutter test` otherwise
  # uninstalls it at the end, deleting what part B must find.
  keep=(); [[ $target == *restart_a* ]] && keep=(--no-uninstall)
  flutter test -d $DEV --dart-define=FLOWBOARD_API=http://$HOST:$PORT $keep $target || RC=1
done
exit $RC
