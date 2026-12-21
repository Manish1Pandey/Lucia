#!/bin/zsh
# On the bench Mac, cwd = ~/lucia-bench/Desktop/Lucia/examples/flowboard/app (run via run-android.sh / lrun):
#   soak_android.sh [minutes=60] [extra flutter drive args, e.g. --dart-define=SOAK_CLEAR_LOG=false]
# Starts the flowboard server on a temp DB, runs integration_test/soak_test.dart in profile mode
# on emulator-5554 with flutter drive, and samples dumpsys meminfo every 30 s and logcat errors.
# Output: results/soak_<timestamp>/ (drive.log, meminfo.tsv, logcat_errors.txt, logcat_flutter.txt).
source $HOME/lucia-bench/env.sh
MIN=${1:-60}; shift 2>/dev/null; EXTRA=("$@"); DEV=emulator-5554; PKG=dev.flowboard.flowboard
FB=$LB/Desktop/Lucia/examples/flowboard
OUT=$PWD/results/soak_$(date +%Y%m%d-%H%M%S); mkdir -p $OUT
for i in {1..90}; do [[ $(adb -s $DEV shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]] && break; sleep 2; done
DB=$LB/tmp/flowboard_soak_$$.db
(cd $FB/server && dart pub get >/dev/null 2>&1)
(cd $FB/server && exec dart run bin/server.dart --port 8099 --db $DB) > $OUT/server.log 2>&1 &
SP=$!
for i in {1..60}; do curl -s -o /dev/null http://127.0.0.1:8099/ && break; sleep 1; done
# Profile builds enforce Android's cleartext policy for dart:io; loopback is allowed, so the
# app talks to the host server through adb reverse on 127.0.0.1 (no app change needed).
adb -s $DEV reverse tcp:8099 tcp:8099
adb -s $DEV logcat -c
adb -s $DEV logcat -v time '*:E' > $OUT/logcat_errors.txt 2>&1 &
LE=$!
adb -s $DEV logcat -v time -s flutter:I > $OUT/logcat_flutter.txt 2>&1 &
LF=$!
( print "time\tsecs\ttotal_pss_kb\ttotal_rss_kb\tnative_heap_pss_kb\tgraphics_kb"; T0=$(date +%s)
  while true; do
    m=$(adb -s $DEV shell dumpsys meminfo $PKG 2>/dev/null)
    pss=$(print -r -- "$m" | awk '/TOTAL PSS:/{print $3; exit}')
    rss=$(print -r -- "$m" | awk '/TOTAL RSS:/{print $6; exit}')
    nat=$(print -r -- "$m" | awk '$1=="Native" && $2=="Heap"{print $3; exit}')
    gfx=$(print -r -- "$m" | awk '$1=="Graphics:"{print $2; exit}')
    [[ -n $pss ]] && print "$(date +%H:%M:%S)\t$(( $(date +%s) - T0 ))\t$pss\t$rss\t$nat\t$gfx"
    # Full meminfo every 5 min (category breakdown: Dart heap shows under the mmap rows).
    (( ($(date +%s) - T0) % 300 < 30 )) && { print "=== $(date +%H:%M:%S) secs=$(( $(date +%s) - T0 ))"; print -r -- "$m"; } >> $OUT/meminfo_full.txt
    sleep 30
  done ) > $OUT/meminfo.tsv 2>&1 &
MS=$!
trap 'adb -s $DEV reverse --remove tcp:8099 2>/dev/null; kill $SP $LE $LF $MS 2>/dev/null; pkill -P $SP 2>/dev/null; pkill -P $MS 2>/dev/null; rm -f $DB*' EXIT INT TERM HUP
cd $FB/app
flutter drive --profile -d $DEV --driver=test_driver/soak_driver.dart --target=integration_test/soak_test.dart \
  --dart-define=FLOWBOARD_API=http://127.0.0.1:8099 --dart-define=SOAK_MINUTES=$MIN "${EXTRA[@]}" > $OUT/drive.log 2>&1
RC=$?
echo "drive exit $RC"
grep -E "SOAK_START|SOAK_END|SOAK min|SOAK_HEAP|SOAK_VM|All tests passed|Some tests failed|EXCEPTION|Error:" $OUT/drive.log | tail -80
echo "meminfo samples: $(($(wc -l < $OUT/meminfo.tsv) - 1)); first/last:"; sed -n 2p $OUT/meminfo.tsv; tail -1 $OUT/meminfo.tsv
echo "logcat errors (app pid lines / all): $(grep -c "$PKG\|flutter" $OUT/logcat_errors.txt) / $(wc -l < $OUT/logcat_errors.txt)"
exit $RC
