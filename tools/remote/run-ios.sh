#!/bin/zsh
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"; . "$LUCIA_ROOT/tools/remote/machines.sh"
# Boot the iPhone 17 simulator on the remote (if not booted), then run.sh with DEVICE -> its UDID.
# Usage: run-ios.sh [--bench] <folder> <command... DEVICE ...>
HERE=${0:A:h}; SIM=${LB_IOS_SIM:-iPhone 17}
SSH=(ssh -o BatchMode=yes -o HostKeyAlias=$LUCIA_BENCH_ALIAS $LUCIA_BENCH_SSH)
UDID=$($SSH "xcrun simctl list devices available | grep -F '    $SIM (' | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/'")
[[ -z $UDID ]] && { echo "simulator '$SIM' not found"; exit 5; }
$SSH "xcrun simctl bootstatus $UDID -b >/dev/null" || exit 5
exec $HERE/run.sh "${@/#%DEVICE/$UDID}"
