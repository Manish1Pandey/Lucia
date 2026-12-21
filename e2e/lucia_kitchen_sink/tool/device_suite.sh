#!/bin/zsh
# The whole device suite on one device: every scenario, then kill and
# relaunch (restart_a, then restart_b as a new process of the same app).
# Part A runs with --no-uninstall: `flutter test` otherwise uninstalls the
# app when it ends, which deletes the files part B must find.
#   tool/device_suite.sh <device> <host the device uses for this machine>
cd ${0:A:h}/..
DEV=$1; HOST=$2
echo "######## ks_test"
tool/e2e.sh $DEV $HOST integration_test/ks_test.dart; R1=$?
echo "######## restart_a"
tool/e2e.sh $DEV $HOST integration_test/restart_a_test.dart --no-uninstall; R2=$?
echo "######## restart_b"
tool/e2e.sh $DEV $HOST integration_test/restart_b_test.dart; R3=$?
echo "######## zero_setup_a"
tool/e2e.sh $DEV $HOST integration_test/zero_setup_a_test.dart --no-uninstall; R4=$?
echo "######## zero_setup_b"
tool/e2e.sh $DEV $HOST integration_test/zero_setup_b_test.dart; R5=$?
echo "######## results ks=$R1 restart_a=$R2 restart_b=$R3 zero_a=$R4 zero_b=$R5"
(( R1 == 0 && R2 == 0 && R3 == 0 && R4 == 0 && R5 == 0 ))
