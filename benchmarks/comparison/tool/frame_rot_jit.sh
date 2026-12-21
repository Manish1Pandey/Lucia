#!/bin/zsh
# Row 11 (Mac JIT frame per cart add), fair order: one fresh process per
# library per round, start position rotated by one each round, so with
# ROUNDS = 10 every library runs once in every position.
# Usage: tool/frame_rot_jit.sh [ROUNDS]   prints "FRAME <round> <pos> <lib> <us>"
R=${1:-10}
LIBS=(Lucia Riverpod "Riverpod gen" BLoC "BLoC Cubit" GetX Provider MobX signals Redux)
N=${#LIBS}
for (( r = 0; r < R; r++ )); do
  for (( p = 0; p < N; p++ )); do
    lib=${LIBS[$(( (p + r) % N + 1 ))]}
    out=$(flutter test --timeout 600s test/scenario_test.dart --plain-name "$lib: frame cost" 2>&1)
    v=$(print -r -- "$out" | grep -E "^FRAME " | awk '{print $NF}')
    [[ -z $v ]] && { print -r -- "$out" | tail -20; v=NA; }
    print "FRAME $r $p $lib $v"
  done
done
