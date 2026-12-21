#!/bin/zsh
# Runs integration_test/profile_bench_test.dart (or $2) as a profile-mode macOS app and keeps its
# window frontmost (a covered window stops getting frames). usage: profile_drive.sh [rounds] [target]
APP=lucia_router_comparison
(
  while sleep 2; do
    pgrep -x $APP >/dev/null || continue
    front=$(lsappinfo info -only name "$(lsappinfo front)" 2>/dev/null)
    [[ $front == *\"$APP\"* ]] || osascript -e "tell application \"$APP\" to activate" >/dev/null 2>&1
  done
) &
K=$!
trap "kill $K 2>/dev/null" EXIT INT TERM
flutter drive --profile -d macos \
  --driver=test_driver/integration_test.dart \
  --target=${2:-integration_test/profile_bench_test.dart} \
  --dart-define=ROUNDS=${1:-6}
