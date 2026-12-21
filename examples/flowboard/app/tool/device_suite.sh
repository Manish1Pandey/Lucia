#!/bin/zsh
# Flowboard's device suite: the original app_test, the e2e suite, then kill
# and relaunch (restart_a, then restart_b as a new process).
#   tool/device_suite.sh <device> <host the device uses for this machine>
cd ${0:A:h}/..
tool/e2e.sh $1 $2 integration_test/app_test.dart integration_test/e2e_test.dart integration_test/restart_a_test.dart integration_test/restart_b_test.dart
