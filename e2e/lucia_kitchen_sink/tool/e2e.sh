#!/bin/zsh
# On the test host: start tool/server.dart on a free port, run `flutter test`
# with the app pointed at it, stop the server.
#   tool/e2e.sh <device|-> <host the app uses for this machine> <flutter test args...>
#   tool/e2e.sh emulator-5554 10.0.2.2 integration_test/ks_test.dart
#   tool/e2e.sh - 127.0.0.1 --platform chrome test/web_e2e_test.dart
[[ -f $HOME/lucia-bench/env.sh ]] && source $HOME/lucia-bench/env.sh
DEV=$1; HOST=$2; shift 2
cd ${0:A:h}/..
PORT=$(( 18100 + RANDOM % 800 ))
while lsof -iTCP:$PORT -sTCP:LISTEN >/dev/null 2>&1; do PORT=$(( PORT + 1 )); done
LOG=${TMPDIR:-/tmp}/ks_server_$PORT.log
dart tool/server.dart --port $PORT > $LOG 2>&1 &
SP=$!
trap 'kill $SP 2>/dev/null' EXIT INT TERM HUP
for i in {1..60}; do curl -s -o /dev/null http://127.0.0.1:$PORT/stats && break; sleep 0.5; done
echo "[e2e] server :$PORT (pid $SP), app uses http://$HOST:$PORT"
# a bench may have paused the device just before; wait until it is back
if [[ $DEV == emulator-* ]]; then
  for i in {1..90}; do [[ $(adb -s $DEV shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]] && break; sleep 2; done
elif [[ $DEV == *-*-*-*-* ]]; then xcrun simctl bootstatus $DEV -b >/dev/null 2>&1
elif [[ $HOST == 127.0.0.1 ]] && adb -s $DEV get-state >/dev/null 2>&1; then
  # A USB phone reaches this Mac's loopback server through adb reverse.
  adb -s $DEV reverse tcp:$PORT tcp:$PORT >/dev/null
  trap 'adb -s $DEV reverse --remove tcp:$PORT >/dev/null 2>&1; kill $SP 2>/dev/null' EXIT INT TERM HUP
fi
D=(); [[ $DEV != - ]] && D=(-d $DEV)
# The web suite is the scenarios plus the zero-setup storage check (its own
# suite: it must read before anything sets Lucia.storage).
EXTRA=(); [[ " $* " == *" test/web_e2e_test.dart "* ]] && EXTRA=(test/web_zero_setup_test.dart)
flutter test $D --dart-define=KS_API=http://$HOST:$PORT "$@" $EXTRA
RC=$?
echo "[e2e] server calls: $(curl -s http://127.0.0.1:$PORT/stats)"
exit $RC
