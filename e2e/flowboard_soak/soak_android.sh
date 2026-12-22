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
# meminfo.tsv every 30 s: TOTAL and the App Summary rows, plus the category rows that move
# (Native Heap Pss and its mallinfo Alloc, Unknown = unnamed anon mmap, Other mmap, GL/EGL mtrack).
( print "time\tsecs\ttotal_pss_kb\ttotal_rss_kb\tnative_heap_pss_kb\tgraphics_kb\tnative_alloc_kb\tjava_heap_kb\tcode_kb\tstack_kb\tprivate_other_kb\tsystem_kb\tunknown_pss_kb\tother_mmap_kb\tgl_mtrack_kb\tegl_mtrack_kb\tdalvik_other_kb"; T0=$(date +%s)
  while true; do
    m=$(adb -s $DEV shell dumpsys meminfo $PKG 2>/dev/null)
    row=$(print -r -- "$m" | awk '
      /TOTAL PSS:/ {pss=$3; rss=$6}
      $1=="Native" && $2=="Heap" && !nh {nh=$3; na=$9; next}
      $1=="Java" && $2=="Heap:" {jh=$3}  $1=="Native" && $2=="Heap:" {}  $1=="Code:" {code=$2}
      $1=="Stack:" {st=$2}  $1=="Graphics:" {gfx=$2}  $1=="Private" && $2=="Other:" {po=$3}  $1=="System:" {sys=$2}
      $1=="Unknown" && NF>2 && !un {un=$2}  $1=="Other" && $2=="mmap" {om=$3}
      $1=="GL" && $2=="mtrack" {gl=$3}  $1=="EGL" && $2=="mtrack" {egl=$3}  $1=="Dalvik" && $2=="Other" {dot=$3}
      END {if (pss) printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s", pss,rss,nh,gfx+0,na,jh,code,st,po,sys,un+0,om+0,gl+0,egl+0,dot+0}')
    [[ -n $row ]] && print "$(date +%H:%M:%S)\t$(( $(date +%s) - T0 ))\t$row"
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
# per-mapping (smaps, from the app) and VM process breakdowns over time: first and last value per label
grep -oE "SOAK_(MAPS|IMG|PROC|RASTER) .*" $OUT/drive.log > $OUT/breakdown.txt
for kind in MAPS PROC; do
  awk -v k="SOAK_$kind" '$1==k { split($2,a,"="); lab=$3; v=$4; sub(/^[a-z_]+=/,"",v)
      if (!(lab in first)) {first[lab]=v; fm[lab]=a[2]; order[++n]=lab} last[lab]=v; lm[lab]=a[2] }
    END { for (i=1;i<=n;i++) { l=order[i]; printf "%s %-40s min %s -> %s: %s -> %s KB (%+d)\n", k, l, fm[l], lm[l], first[l], last[l], last[l]-first[l] } }' $OUT/breakdown.txt
done
echo "meminfo samples: $(($(wc -l < $OUT/meminfo.tsv) - 1)); first/last:"; sed -n 2p $OUT/meminfo.tsv; tail -1 $OUT/meminfo.tsv
echo "logcat errors (app pid lines / all): $(grep -c "$PKG\|flutter" $OUT/logcat_errors.txt) / $(wc -l < $OUT/logcat_errors.txt)"
exit $RC
