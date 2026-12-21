#!/bin/zsh
# usage: tool/run.sh <builddir> <rounds>   interleaved page loads (fair method: listeners read the value), every library, Lucia's Cell and opt-in LeanIntCell.
# env REPS (change-one sets, default 1e6), PASSES (change-all passes over 10,000 stores, default 100)
# Stream-based libraries (BLoC, Redux, Riverpod) queue every event before the flush, so they use
# REPS_SLOW/PASSES_SLOW (default 1e5 / 10). Per-set ns is comparable across both.
cd "$(dirname $0)/.."; B=$1; R=$2; export PAGE_TIMEOUT=120
one(){ local reps=${REPS:-1000000} passes=${PASSES:-100}
  [[ $3 == (BLoC|Redux|Riverpod) ]] && { reps=${REPS_SLOW:-100000}; passes=${PASSES_SLOW:-10}; }
  QS="reps=$reps&passes=$passes" python3 runner/run.py $B/$1 $3 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('one %.2f all %.2f sink %d'%(d['change_one_ms_med']*1e6/d['reps'],d['change_all_ms_med']*1e6/(d['passes']*10000),d['sink']!=0))
except Exception: print('FAIL', t[:300].replace(chr(10),' '))"; }
for r in $(seq $R); do
  for v in new; do
    for l in Lucia LuciaLean signals MobX BLoC Redux Riverpod; do echo "r$r $v pure $l $(one j$v x $l)"; done
    for l in Provider ProviderEq ValueNotifier GetX Lucia LuciaLean; do echo "r$r $v flutter $l $(one f$v x $l)"; done
  done
done
echo FIN
