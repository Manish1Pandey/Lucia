#!/bin/zsh
# Run a BENCH on this work Mac, alone: it takes every local_test.sh slot (so no
# local test runs beside it), then waits for the CPU to be quiet.
# Usage: local_bench.sh <folder relative to ~/Desktop> <cmd...>
# Results are only comparable within one run on one machine: record the machine
# ("work Mac, Flutter 3.50.1") next to any number you put in the scorecard.
export PATH=$HOME/Toolkit/flutter/bin:$PATH
SLOTS=/private/tmp/claude-502/s/987936340861/scratchpad/local_slots
BLOCK=$SLOTS/bench.lock
MAXCPU=${LB_MAX_CPU:-300}; STEADY=30; WAIT=${LB_WAIT:-7200}   # this Mac idles near 180% (VS Code, Sophos)
mkdir -p $SLOTS
DIR=$HOME/Desktop/$1; shift
[[ -d $DIR ]] || { echo "[local_bench] no folder $DIR" >&2; exit 70; }
(( $# )) || { echo "usage: local_bench.sh <folder> <cmd...>" >&2; exit 64; }
cpu_busy() { ps -Ao %cpu=,command= | grep -vE 'local_bench|ps -Ao' | awk '{s+=$1} END{printf "%d", s}'; }
LIMIT=$((SECONDS + WAIT))
# 1. one bench at a time
until mkdir $BLOCK 2>/dev/null; do
  p=$(cat $BLOCK/pid 2>/dev/null); [[ -n $p ]] && ! kill -0 $p 2>/dev/null && rm -rf $BLOCK && continue
  (( SECONDS < LIMIT )) || { echo "[local_bench] gave up waiting for the bench lock" >&2; exit 75; }
  sleep 5
done
echo $$ > $BLOCK/pid
HELD=()
# free only what this process still owns (a path may have passed to another job)
free_own() { [[ "$(cat $1/pid 2>/dev/null)" == "$$" ]] && rm -rf $1; }
cleanup() { for s in $HELD; do free_own $s; done; free_own $BLOCK; }
trap cleanup EXIT INT TERM HUP
# 2. take all test slots (waits for running local tests to finish)
for i in 1 2 3; do
  until mkdir $SLOTS/s$i 2>/dev/null; do
    p=$(cat $SLOTS/s$i/pid 2>/dev/null); [[ -n $p ]] && ! kill -0 $p 2>/dev/null && rm -rf $SLOTS/s$i && continue
    (( SECONDS < LIMIT )) || { echo "[local_bench] gave up waiting for test slots" >&2; exit 75; }
    sleep 3
  done
  echo $$ > $SLOTS/s$i/pid; HELD+=($SLOTS/s$i)
done
# 3. wait for a quiet CPU
low=""
while true; do
  c=$(cpu_busy)
  if (( c <= MAXCPU )); then [[ -z $low ]] && low=$SECONDS; (( SECONDS - low >= STEADY )) && break
  else low=""; fi
  (( SECONDS < LIMIT )) || { echo "[local_bench] gave up waiting for a quiet CPU (now ${c}%)" >&2; exit 75; }
  sleep 3
done
[[ "$(cat $BLOCK/pid 2>/dev/null)" == "$$" ]] || { echo "[local_bench] lost the bench lock; not running (re-run me)" >&2; exit 75; }
echo "[local_bench] starting on work Mac (Flutter 3.50.1), load $(sysctl -n vm.loadavg)" >&2
cd $DIR && "$@"
rc=$?
echo "[local_bench] done rc=$rc, load $(sysctl -n vm.loadavg)" >&2
exit $rc
