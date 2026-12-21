#!/bin/zsh
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"; . "$LUCIA_ROOT/tools/remote/machines.sh"
ssh -o BatchMode=yes -o HostKeyAlias=$LUCIA_BENCH_ALIAS $LUCIA_BENCH_SSH 'source ~/lucia-bench/env.sh; adb -s emulator-5554 emu kill'
