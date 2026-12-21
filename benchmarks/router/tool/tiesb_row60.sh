#!/bin/zsh
# Row 60 re-measure: interleaved bench, N runs, WARM_ROUNDS untimed rounds per router.
# usage: tool/tiesb_row60.sh <runs> <warm_rounds> <tag>
cd ${0:A:h}/..
for i in $(seq 1 ${1:-2}); do
  flutter test test/interleaved_bench_test.dart --dart-define=INTERLEAVED=true --dart-define=WARM_ROUNDS=${2:-4} --timeout 60m 2>&1 | grep -E "INTERLEAVED|Some tests failed" | sed "s/^.*INTERLEAVED/INTERLEAVED/"
  cp results/interleaved.json results/interleaved_${3:-tiesb}_$i.json
  python3 -c "
import json;d=json.load(open('results/interleaved.json'))
for k,v in d.items(): print('ROUNDS',k,[round(x['pushPopUs']) for x in v])"
done
