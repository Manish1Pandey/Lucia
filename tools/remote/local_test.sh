#!/bin/zsh
# Run a plain TEST (never a bench) on this work Mac.
# Usage: local_test.sh <folder relative to ~/Desktop> <cmd...>
# At most LT_MAX (default 3) runs at once; others wait their turn.
# Benches stay on the bench Mac (run.sh --bench).
export PATH=$HOME/Toolkit/flutter/bin:$PATH
MAX=${LT_MAX:-3}
SLOTS=/private/tmp/claude-502/s/987936340861/scratchpad/local_slots
mkdir -p $SLOTS
DIR=$HOME/Desktop/$1; shift
[[ -d $DIR ]] || { echo "[local_test] no folder $DIR" >&2; exit 70; }
(( $# )) || { echo "usage: local_test.sh <folder> <cmd...>" >&2; exit 64; }
SLOT=""
while [[ -z $SLOT ]]; do
  for i in {1..$MAX}; do
    if mkdir $SLOTS/s$i 2>/dev/null; then echo $$ > $SLOTS/s$i/pid; SLOT=$SLOTS/s$i; break; fi
    p=$(cat $SLOTS/s$i/pid 2>/dev/null)
    [[ -n $p ]] && ! kill -0 $p 2>/dev/null && rm -rf $SLOTS/s$i   # stale slot
  done
  [[ -z $SLOT ]] && sleep 3
done
trap '[[ "$(cat $SLOT/pid 2>/dev/null)" == "$$" ]] && rm -rf $SLOT' EXIT INT TERM HUP
echo "[local_test] running in $DIR (slot ${SLOT:t}): $*" >&2
# watchdog: a run longer than LT_TIMEOUT (default 30 min) is stopped, so a hung
# tool (seen: dart analyze stuck at 0% CPU) cannot block the slots
cd $DIR || exit 70
nice -n 5 "$@" &
CHILD=$!
( sleep ${LT_TIMEOUT:-1800}; kill -0 $CHILD 2>/dev/null && { echo "[local_test] timed out after ${LT_TIMEOUT:-1800}s; stopping" >&2; pkill -TERM -P $CHILD; kill -TERM $CHILD; } ) &
DOG=$!
wait $CHILD; rc=$?
pkill -P $DOG 2>/dev/null; kill $DOG 2>/dev/null
exit $rc
