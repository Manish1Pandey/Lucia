#!/bin/zsh
# Kill and relaunch on one device: part A, then part B as a new process.
# Part A keeps the app installed (--no-uninstall): `flutter test` otherwise
# uninstalls it at the end, deleting the saved file.
#   tool/device_restart.sh <device>
cd ${0:A:h}/..
flutter test -d $1 integration_test/todo_restart_a_test.dart --no-uninstall; A=$?
flutter test -d $1 integration_test/todo_restart_b_test.dart; B=$?
echo "######## todo restart a=$A b=$B"
(( A == 0 && B == 0 ))
