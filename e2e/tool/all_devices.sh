#!/bin/zsh
# Every end-to-end suite on every target, one after another, in one bench
# ticket (on the test Mac, with the Android emulator already booted):
#   iOS Simulator, Android emulator, macOS, Chrome.
#   tool/all_devices.sh [ios] [android] [macos] [web]   (default: all four)
# Prints "######## <target> <suite> rc=<n>" per suite and a summary.
cd ${0:A:h}/..
[[ -f $HOME/lucia-bench/env.sh ]] && source $HOME/lucia-bench/env.sh
KS=$PWD/lucia_kitchen_sink
FB=$PWD/../examples/flowboard/app
TODO=$PWD/../benchmarks/learnability/lucia_todo_rerun
SIM=${LB_IOS_SIM:-iPhone 17}
EMU=emulator-5554
TARGETS=(${@:-ios android macos web})
SUMMARY=()

suite() { # <target> <name> <dir> <command...>
  local target=$1 name=$2 dir=$3; shift 3
  echo "######## $target $name"
  (cd $dir && "$@"); local rc=$?
  echo "######## $target $name rc=$rc"
  SUMMARY+=("$target $name rc=$rc")
}

fresh() { flutter clean >/dev/null 2>&1; flutter pub get >/dev/null; }

for target in $TARGETS; do
  case $target in
    ios)
      UDID=$(xcrun simctl list devices available | grep -F "    $SIM (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
      xcrun simctl bootstatus $UDID -b >/dev/null
      suite ios kitchen_sink $KS zsh -c "$(typeset -f fresh); fresh; tool/device_suite.sh $UDID 127.0.0.1"
      suite ios todo_restart $TODO zsh -c "$(typeset -f fresh); fresh; tool/device_restart.sh $UDID"
      suite ios flowboard $FB zsh -c "$(typeset -f fresh); fresh; tool/device_suite.sh $UDID 127.0.0.1";;
    android)
      suite android kitchen_sink $KS tool/device_suite.sh $EMU 10.0.2.2
      suite android todo_restart $TODO tool/device_restart.sh $EMU
      suite android flowboard $FB tool/device_suite.sh $EMU 10.0.2.2;;
    macos)
      suite macos kitchen_sink $KS zsh -c "$(typeset -f fresh); fresh; tool/device_suite.sh macos 127.0.0.1"
      suite macos todo_restart $TODO tool/device_restart.sh macos
      suite macos flowboard $FB zsh -c "$(typeset -f fresh); fresh; tool/device_suite.sh macos 127.0.0.1";;
    web)
      suite web kitchen_sink $KS tool/e2e.sh - 127.0.0.1 --platform chrome test/web_e2e_test.dart;;
  esac
done

echo "######## summary"
printf '%s\n' $SUMMARY
for s in $SUMMARY; do [[ $s == *rc=0 ]] || exit 1; done
