#!/bin/zsh
cd "$(dirname $0)"; mkdir -p results
export PAGE_TIMEOUT=120
trap 'pkill -f luciaweb-chr-; pkill -P $$' EXIT INT TERM HUP
one(){ QS='reps=1000000&passes=30' python3 runner/run.py out/$1 $2 | python3 -c "
import sys,json
t=sys.stdin.read()
try:
  d=json.loads(t); print('%.2f %.2f'%(d['change_one_ms_med']*1e6/1e6,d['change_all_ms_med']*1e6/3e5))
except Exception: print('FAIL', t[:300].replace(chr(10),' '))"; }
for r in 1 2 3; do
  for x in wv0:Lucia wv4:Lucia wv6:Lucia wg1:Lucia wg2:Lucia fwasm:Provider jg0:Lucia jg1:Lucia jg2:Lucia fjs:Provider; do
    echo "r$r ${x%%:*} $(one ${x%%:*} ${x##*:})" >> results/variants.txt
  done
done
echo FIN >> results/variants.txt
