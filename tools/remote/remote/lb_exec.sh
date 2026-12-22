#!/bin/zsh
# Remote side of run.sh.  lb_exec.sh <bench|test> <dir> <pubdir> <mark> <command string> [emulator]
# 6th arg `emulator` (run.sh --emulator, always set by run-android.sh): the run needs AVD lucia_bench.
#   bench: pause_devices keeps (or boots) a headless one for it instead of shutting it down, and
#          shuts it down at the end if it booted it.
#   test:  once the run's turn comes, the emulator is started with a visible window if it is not
#          running (a headless one left over is restarted with a window when no other run is active).
# One FIFO ticket queue for tests and benches (~/lucia-bench/queue); folders in queue/PRIORITY go first:
#   - every run takes a ticket (atomic counter under a mkdir lock); runs are served in order
#   - a bench runs alone: it starts when every earlier ticket has finished, then also waits
#     for CPU use (sum of ps %cpu, emulator/simulator excluded) <= LB_MAX_CPU (150%) for 30 s
#   - up to LB_MAX_TESTS (4) tests run together; a test never starts while an earlier ticket is still waiting
#     (so never past an earlier bench)
#   - waiting gives up after LB_WAIT_SECS (2 h) with exit 75
#   - a bench is capped at LB_BENCH_MAX_SECS (45 min) wall time: its process group is killed
#     (exit 124) and its ticket released
# Stale tickets (owner PID gone) are dropped. Orphaned flutter_tools / bench-runner Chrome
# processes (parent gone, older than 20 min) are killed at start. The owner's Chrome is never touched.
source $HOME/lucia-bench/env.sh
MODE=$1 DIR=$2 PUBDIR=$3 MARK=$4 CMD=$5 NEED=$6
MAXLOAD=${LB_MAX_LOAD:-10}; STEADY=${LB_LOAD_STEADY_SECS:-30}; WAIT=${LB_WAIT_SECS:-7200}; MAXTESTS=${LB_MAX_TESTS:-4}; MAXCPU=${LB_MAX_CPU:-150}; BMAX=${LB_BENCH_MAX_SECS:-2700}
Q=$LB/queue; mkdir -p $Q
LIVE=$LB/live.log
# live.log: shown on the remote screen (tail -F); rotated at 20 MB
live() { print -r -- "$*" >> $LIVE; }
if [[ -f $LIVE ]] && (( $(stat -f %z $LIVE) > 20971520 )); then mv -f $LIVE $LIVE.1; : > $LIVE; fi
TICKET=""; CPID=""; LOW_SINCE=""; WD=""; OW=""

qlock()   { local n=0; until mkdir $Q/.lk 2>/dev/null; do (( ++n > 200 )) && { rm -rf $Q/.lk; n=0; }; sleep 0.05; done; }
qunlock() { rm -rf $Q/.lk; }
cleanup() {
  [[ -n $CPID ]] && kill -0 $CPID 2>/dev/null && { kill -TERM -$CPID 2>/dev/null; sleep 2; kill -KILL -$CPID 2>/dev/null; }
  local w; for w in $WD $OW; do pkill -P $w 2>/dev/null; kill $w 2>/dev/null; done   # watchdog / orphan watcher subshells
  (( $+functions[stop_bench_emu] )) && stop_bench_emu
  if (( ${#PAUSED_SIMS} )) || [[ -n $PAUSED_EMU ]]; then restore_devices; fi
  [[ -n $TICKET ]] && rm -f $Q/$TICKET $Q/$TICKET.run
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT TERM HUP
# SSH gone (run.sh killed or network drop): no SIGHUP without a tty, so watch the parent
orphaned() { [[ $(ps -o ppid= -p $$ | tr -d ' ') == 1 ]]; }
load1() { sysctl -n vm.loadavg | awk '{print $2}'; }
# CPU actually in use (percent of one core), not counting the emulator/simulator that a bench pauses anyway.
# The load average is not used as the gate: dozens of waiting queue shells inflate it without using CPU.
cpu_busy() { ps -Ao %cpu=,command= | grep -vE 'qemu-system|netsimd|CoreSimulator|launchd_sim' | awk '{s+=$1} END{printf "%d", s}'; }
said=""; note() { [[ $said == $1 ]] || { echo "[run.sh] $1" >&2; live "[queue] ${DIR#$LB/Desktop/}: $1"; said=$1; }; }
secs() { awk -F'[-:]' '{ if (NF==4) print $1*86400+$2*3600+$3*60+$4; else if (NF==3) print $1*3600+$2*60+$3; else print $1*60+$2 }' <<< $1; }

# orphaned Chrome cleanup (main processes only; helpers exit with them)
ps -Ao pid=,ppid=,etime=,command= | while read pid ppid et cmd; do
  [[ $ppid == 1 && $cmd == */Google\ Chrome.app/Contents/MacOS/Google\ Chrome\ * ]] || continue
  [[ $cmd =~ '--user-data-dir=[^ ]*/(flutter_tools\.[^ /]*|chr-[^ /]*)' ]] || continue
  (( $(secs $et) > 1200 )) || continue
  echo "[run.sh] killing orphaned test Chrome $pid (idle since $et)" >&2; kill $pid 2>/dev/null
done

# take a ticket
qlock
N=$(( $(cat $Q/next 2>/dev/null || echo 0) + 1 )); echo $N > $Q/next
# Priority: folders listed (one prefix per line, relative to ~/Desktop) in $Q/PRIORITY go ahead of all others.
PRIO=0; REL=${DIR#$LB/Desktop/}
if [[ -f $Q/PRIORITY ]]; then while read -r pre; do [[ -n $pre && $REL == ${pre}* ]] && PRIO=1; done < $Q/PRIORITY; fi
TICKET=$(printf 't.%09d' $N); printf '%s %s\n%s\n' $MODE $$ $PRIO > $Q/$TICKET   # line 1 stays "mode pid" so older readers keep working
qunlock

LIMIT=$((SECONDS + WAIT))
while true; do
  qlock
  # drop stale tickets
  [[ -f $Q/$TICKET ]] || printf '%s %s\n%s\n' $MODE $$ $PRIO > $Q/$TICKET   # self-heal
  for t in $Q/t.<->(N); do { read m p _ < $t } 2>/dev/null; kill -0 $p 2>/dev/null || rm -f $t $t.run; done
  earlier=(); for t in $Q/t.<->(N); do tp=0; { { read _m _p; read tp } < $t } 2>/dev/null; [[ $tp == <-> ]] || tp=0
    if (( tp > PRIO )) || { (( tp == PRIO )) && [[ ${t:t} < $TICKET ]]; }; then earlier+=($t); fi; done
  running=($Q/t.<->.run(N))
  go=0
  # runs started by the previous lb_exec version (bench.lock / slots) still count
  legacy=0; for l in $LB/bench.lock $LB/slots/slot1 $LB/slots/slot2; do
    [[ -d $l ]] || continue; p=$(cat $l/pid 2>/dev/null)
    if [[ -n $p ]] && kill -0 $p 2>/dev/null; then legacy=1; else rm -rf $l; fi; done
  if [[ -e $Q/PAUSE ]]; then legacy=1   # queue paused by maintenance: start nothing new
  fi
  if (( legacy )); then :
  elif [[ $MODE == bench ]]; then
    (( ${#earlier} == 0 && ${#running} == 0 )) && go=1
  else
    waiting=0; for t in $earlier; do [[ -f $t.run ]] || waiting=1; done
    for r in $running; do m=bench; { read m p _ < ${r%.run} } 2>/dev/null; [[ $m == bench ]] && waiting=1; done   # no ticket file: assume bench   # never beside a bench
    (( waiting == 0 && ${#running} < MAXTESTS )) && go=1
  fi
  if (( go )) && [[ $MODE == bench ]]; then
    if (( $(cpu_busy) <= MAXCPU )); then
      [[ -z $LOW_SINCE ]] && LOW_SINCE=$SECONDS
    else LOW_SINCE=""; fi
  fi
  if (( go )) && [[ $MODE == bench ]] && { [[ -z $LOW_SINCE ]] || (( SECONDS - LOW_SINCE < STEADY )); }; then
    go=0; qunlock; note "bench is next; waiting for CPU use <= ${MAXCPU}% for ${STEADY}s (now $(cpu_busy)%)"
  elif (( go )); then
    touch $Q/$TICKET.run; qunlock; break
  else
    qunlock; note "queued as ticket $N ($MODE); ${#earlier} run(s) ahead$( (( legacy )) && echo ", older-style run active")"
  fi
  orphaned && exit 130
  (( SECONDS < LIMIT )) || { echo "[run.sh] gave up after $((WAIT/60)) min in the queue; command NOT run" >&2; exit 75; }
  sleep 3
done

# Visible simulator/emulator add load: pause them for a bench, restore afterwards.
# A bench that needs the emulator (NEED=emulator) keeps a headless lucia_bench running (or boots
# one) and owns it: it is shut down when the bench ends, before the paused devices come back.
PAUSED_SIMS=(); PAUSED_EMU=""; BENCH_EMU=""
emu_up()       { adb devices 2>/dev/null | grep -q '^emulator-5554'; }
emu_headless() { ps -Ao command= | grep -q 'qemu-system.*-avd lucia_bench.*-no-windo[w]'; }   # [w]: grep must not match itself
emu_booted()   { [[ $(adb -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]]; }
emu_start()    { nohup emulator -avd lucia_bench -port 5554 "$@" -no-audio -no-boot-anim -no-snapshot-save > $LB/tmp/emulator.log 2>&1 & }
emu_kill()     { adb -s emulator-5554 emu kill >/dev/null 2>&1; local i; for i in {1..20}; do emu_up || break; sleep 1; done; }
pause_devices() {
  PAUSED_SIMS=($(xcrun simctl list devices booted 2>/dev/null | grep -oE '[0-9A-F-]{36}'))
  for u in $PAUSED_SIMS; do xcrun simctl shutdown $u 2>/dev/null; done
  if emu_up; then
    if [[ $NEED == emulator ]] && emu_headless; then BENCH_EMU=kept   # already what the bench wants
    else PAUSED_EMU=$(emu_headless && echo headless || echo window); emu_kill; sleep 2; fi
  fi
  (( ${#PAUSED_SIMS} )) || [[ -n $PAUSED_EMU ]] && live "[bench] paused devices: sims=${PAUSED_SIMS[*]:-none} emulator=${PAUSED_EMU:-none}"
  if [[ $NEED == emulator ]]; then
    if [[ -z $BENCH_EMU ]]; then
      [[ -d $ANDROID_AVD_HOME/lucia_bench.avd ]] || { echo "[run.sh] AVD missing: run setup-android.sh" >&2; exit 5; }
      mkdir -p $LB/tmp; emu_start -no-window; BENCH_EMU=booted
    fi
    local i; for i in {1..120}; do emu_booted && break; sleep 2; done
    emu_booted || { echo "[run.sh] bench emulator did not boot in 240 s" >&2; exit 5; }
    # let post-boot work (package scans, dexopt) die down before timing starts
    [[ $BENCH_EMU == booted ]] && sleep ${LB_EMU_SETTLE_SECS:-30}
    live "[bench] emulator-5554 headless for this bench ($BENCH_EMU)"; echo "[run.sh] emulator-5554 headless for this bench ($BENCH_EMU)" >&2
  fi
}
stop_bench_emu() {   # a booted one is the bench's own; a kept (already headless) one stays up
  [[ $BENCH_EMU == booted ]] && emu_kill
  BENCH_EMU=""
}
restore_devices() {
  for u in $PAUSED_SIMS; do xcrun simctl boot $u 2>/dev/null; done
  if [[ -n $PAUSED_EMU ]]; then
    local w=(); [[ $PAUSED_EMU == headless ]] && w=(-no-window)
    emu_start $w
    # wait for boot so the next queued run finds the device
    local i; for i in {1..90}; do emu_booted && break; sleep 2; done
  fi
  (( ${#PAUSED_SIMS} )) || [[ -n $PAUSED_EMU ]] && live "[bench] restored devices"
  PAUSED_SIMS=(); PAUSED_EMU=""
}

ensure_test_emu() {
  if emu_up && emu_headless; then
    local others=($Q/t.<->.run(N)); others=(${others:#$Q/$TICKET.run})
    (( ${#others} == 0 )) && { emu_kill; sleep 2; }
  fi
  if ! emu_up; then
    [[ -d $ANDROID_AVD_HOME/lucia_bench.avd ]] || { echo "[run.sh] AVD missing: run setup-android.sh" >&2; exit 5; }
    mkdir -p $LB/tmp; emu_start
  fi
  local i; for i in {1..120}; do emu_booted && break; sleep 2; done
  emu_booted || { echo "[run.sh] emulator did not boot in 240 s" >&2; exit 5; }
}

if [[ $MODE != bench && $NEED == emulator ]]; then ensure_test_emu; fi
if [[ $MODE == bench ]]; then pause_devices; export LB_TEST_CONCURRENCY=1; LOAD_START=$(sysctl -n vm.loadavg | tr -d '{}' | xargs); echo "[run.sh] bench starting (ticket $N, load $LOAD_START)" >&2
else export LB_TEST_CONCURRENCY=${LB_TEST_CONCURRENCY:-4}; fi

cd $DIR || exit 4
[[ -f $PUBDIR/pubspec.yaml ]] && (cd $PUBDIR && flutter pub get >/dev/null 2>&1 || echo "[run.sh] pub get failed in $PUBDIR" >&2)
touch $MARK
live ""
live "======== $(date '+%Y-%m-%d %H:%M:%S')  [$MODE]  ${DIR#$LB/Desktop/}  \$ $CMD"
# run in its own process group so the whole tree can be killed; output also goes to live.log
perl -e 'setpgrp(0,0); exec @ARGV' zsh -c "{ $CMD ; } 2>&1 | tee -a $LIVE; exit \${pipestatus[1]}" &
CPID=$!
WD=""
if [[ $MODE == bench ]]; then
  ( sleep $BMAX; kill -0 $CPID 2>/dev/null || exit 0
    echo "[run.sh] bench exceeded $((BMAX/60)) min; killing it" >&2
    touch $MARK.timeout; kill -TERM -$CPID 2>/dev/null; sleep 10; kill -KILL -$CPID 2>/dev/null ) &
  WD=$!
fi
( while kill -0 $CPID 2>/dev/null; do
    if orphaned; then kill -TERM -$CPID 2>/dev/null; sleep 5; kill -KILL -$CPID 2>/dev/null; break; fi
    sleep 5; done ) &
OW=$!
wait $CPID; RC=$?
pkill -P $OW 2>/dev/null; kill $OW 2>/dev/null
CPID=""
[[ -n $WD ]] && { pkill -P $WD 2>/dev/null; kill $WD 2>/dev/null; }
[[ -f $MARK.timeout ]] && { rm -f $MARK.timeout; RC=124; }
[[ $MODE == bench ]] && echo "LB_LOAD start=[$LOAD_START] end=[$(sysctl -n vm.loadavg | tr -d '{}' | xargs)] (1/5/15-min)" >&2
live "======== exit $RC  ${DIR#$LB/Desktop/}  ($(date '+%H:%M:%S'))"
[[ $MODE == bench ]] && { stop_bench_emu; restore_devices; }
exit $RC
