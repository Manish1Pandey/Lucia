#!/bin/zsh
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"; . "$LUCIA_ROOT/tools/remote/machines.sh"
# Run a command against AVD lucia_bench on the remote with DEVICE -> emulator-5554.
# The emulator is handled on the remote by lb_exec when the run's turn in the queue comes
# (run.sh --emulator), so a queued run never fights a bench over it:
#   test run: started with a visible window on the remote screen if it is not running.
#   --bench:  other simulators/emulators are paused, a headless lucia_bench is kept or booted for
#             the bench, then shut down and the paused devices restored when the bench ends.
# Usage: run-android.sh [--bench] <folder> <command... DEVICE ...>
HERE=${0:A:h}
B=(); [[ $1 == --bench ]] && { B=(--bench); shift; }
exec $HERE/run.sh $B --emulator "${@/#%DEVICE/emulator-5554}"
