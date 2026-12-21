#!/bin/zsh
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"; . "$LUCIA_ROOT/tools/remote/machines.sh"
# lrun.sh: run.sh with a longer queue wait (LB_WAIT_SECS, default 4 h) for long soak/bench runs.
# Run a command on the remote bench Mac inside ~/lucia-bench/Desktop/<folder>.
# Usage: run.sh [--bench] [--no-sync] <folder relative to ~/Desktop> <command...>
#   (no flag)  test run: FIFO ticket queue, up to 2 tests together, never past an earlier bench;
#              `flutter test` gets --concurrency=4 unless the command sets it.
#   --bench    benchmark: runs alone once all earlier tickets finished and the 1-min load stayed
#              <= 10 for 30 s; load at start/end goes to output.log and results/.../load.txt;
#              `flutter test` gets --concurrency=1.
#              Benches run alone, in FIFO order with tests, capped at 45 min (exit 124).
#              Waiting in the queue gives up after 30 min (exit 75).
# Exit code: the command's own, or non-zero (70/75/124/3/4) whenever it did not run or finish.
#   --no-sync  skip the sync step.
# Syncs first, runs `flutter pub get` (workspace root for lucia/..., else the folder),
# streams output, copies files the command created/changed back to
# ~/Desktop/Lucia/tools/remote/results/<timestamp>_<name>/, returns the command's exit code.
HERE=$HOME/Desktop/Lucia/tools/remote  # same results/ and sync as run.sh
REMOTE=$LUCIA_BENCH_SSH
SSHOPTS=(-o BatchMode=yes -o HostKeyAlias=$LUCIA_BENCH_ALIAS -o ServerAliveInterval=30)
RB=~/lucia-bench
MODE=test; SYNC=1
while [[ $1 == --* ]]; do
  case $1 in --bench) MODE=bench;; --no-sync) SYNC=0;; *) echo "unknown option $1"; exit 2;; esac; shift
done
[[ $# -lt 2 ]] && { echo "usage: run.sh [--bench] [--no-sync] <folder> <command...>"; exit 2; }
FOLDER=${1%/}; shift
CMD=${(j: :)${(q)@}}
NAME=${FOLDER//\//_}
TS=$(date +%Y%m%d-%H%M%S)
OUT=$HERE/results/${TS}_${NAME}_$$
mkdir -p $OUT

if (( SYNC )); then $HERE/sync.sh >/dev/null || { echo "sync failed"; exit 3; }; fi

if [[ $FOLDER == lucia || $FOLDER == lucia/* ]]; then PUBDIR=$RB/Desktop/lucia; else PUBDIR=$RB/Desktop/$FOLDER; fi
MARK=$RB/tmp/.mark_${TS}_$$
echo "$CMD" > $OUT/command.txt
ssh $SSHOPTS $REMOTE "mkdir -p $RB/tmp; LB_WAIT_SECS=${LB_WAIT_SECS:-14400} $RB/bin/lb_exec.sh $MODE $RB/Desktop/$FOLDER $PUBDIR $MARK $(printf %q "$CMD")" 2>&1 | tee $OUT/output.log
RC=${pipestatus[1]}
STARTED=$(ssh $SSHOPTS $REMOTE "[ -f $MARK ] && echo yes")
if [[ $STARTED != yes ]]; then
  echo "[run.sh] the command did not run (remote exit $RC)" >&2
  (( RC == 0 )) && RC=70
fi

# Copy back files the command created or changed (not build/.dart_tool).
ssh $SSHOPTS $REMOTE "cd $RB/Desktop/$FOLDER 2>/dev/null && [ -f $MARK ] && find . \( -name build -o -name .dart_tool -o -name .gradle \) -prune -o -type f -newer $MARK -print | head -500 | tar -cf - -T - 2>/dev/null; rm -f $MARK" | tar -xf - -C $OUT 2>/dev/null
grep -E 'bench starting|^LB_LOAD' $OUT/output.log > $OUT/load.txt 2>/dev/null || rm -f $OUT/load.txt
echo "$RC" > $OUT/exit_code
echo "[run.sh] exit $RC, results in $OUT" >&2
exit $RC
