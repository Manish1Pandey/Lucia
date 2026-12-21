#!/bin/zsh
# compile + correctness smoke for every variant
cd ${0:A:h}/..
for v in v_*; do
  (cd $v/bench && flutter pub get --offline >/tmp/row7_pub_$v.log 2>&1 || { echo "$v PUBGET FAIL"; tail -5 /tmp/row7_pub_$v.log; })
  (cd $v/bench && flutter test --timeout 120s test/smoke_test.dart 2>&1 | grep -aE 'Error|error:|All tests passed|Some tests failed' | head -8 | sed "s/^/$v /")
done
