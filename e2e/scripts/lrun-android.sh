#!/bin/zsh
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"; . "$LUCIA_ROOT/tools/remote/machines.sh"
# lrun-android.sh: run-android.sh, but through lrun.sh (4 h queue wait).
# Start AVD lucia_bench on the remote (if not running), then run.sh with DEVICE -> emulator-5554.
# Test runs get a visible emulator window on the remote screen; --bench runs a headless one
# (lb_exec also pauses visible devices during benches).
# Usage: run-android.sh [--bench] <folder> <command... DEVICE ...>
HERE=${0:A:h}
SSH=(ssh -o BatchMode=yes -o HostKeyAlias=$LUCIA_BENCH_ALIAS $LUCIA_BENCH_SSH)
WIN=""; [[ $1 == --bench ]] && WIN="-no-window"
$SSH "source ~/lucia-bench/env.sh; mkdir -p \$LB/tmp
  running=\$(adb devices | grep -c '^emulator-5554')
  if [ \$running = 1 ] && [ -z '$WIN' ] && ps -Ao command= | grep -q 'qemu-system.*-avd lucia_bench.*-no-window'; then
    adb -s emulator-5554 emu kill >/dev/null; sleep 4; running=0; fi
  if [ \$running = 0 ]; then
    [ -d \$ANDROID_AVD_HOME/lucia_bench.avd ] || { echo 'AVD missing: run setup-android.sh'; exit 5; }
    nohup emulator -avd lucia_bench -port 5554 $WIN -no-audio -no-boot-anim -no-snapshot-save > \$LB/tmp/emulator.log 2>&1 &
  fi
  adb -s emulator-5554 wait-for-device
  until [ \"\$(adb -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')\" = 1 ]; do sleep 2; done" || exit 5
exec $HOME/Desktop/Lucia/e2e/scripts/lrun.sh "${@/#%DEVICE/emulator-5554}"
