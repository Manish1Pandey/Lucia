#!/bin/zsh
# usage: tool/l2_aot.sh <rounds> <variants (comma)> [workloads (space, quoted)] [--nobuild]
# lean2: rows 10/15/16. Builds metal_l2 for each variant in v/<variant>, then runs
# every variant x workload interleaved, one process per measurement (best of 60
# runs after warm-up, ns/op), then CPU counters (instr, cycles per op, best of 5).
cd "$(dirname $0)/.."; H=$PWD
[[ -z $DART_SDK && -d /Users/Development/flutter ]] && export DART_SDK=/Users/Development/flutter/bin/cache/dart-sdk
export DART_SDK=${DART_SDK:-$(dirname $(dirname $(which flutter)))/bin/cache/dart-sdk}
R=$1; V=(${(s:,:)2}); L=${3:-"set_LuciaLean set_ChangeNotifier set_CNeq set_ValueNotifier set_Lucia set2_LuciaLean set2_ChangeNotifier set2_CNeq set2_ValueNotifier set2_Lucia append_Lucia append_LuciaInt append_ChangeNotifier append2_Lucia append2_LuciaInt append2_ChangeNotifier create_Lucia create_LuciaLean create_ChangeNotifier"}
[[ $4 == --nobuild ]] || (cd metal_l2 && tool/build.sh $V) || exit 1
W=${TMPDIR:-/tmp}/metal_build_l2
uname -n; sysctl -n machdep.cpu.brand_string; $DART_SDK/bin/dart --version 2>&1
for r in $(seq $R); do
  # rotate the workload order each round, variants alternate inside
  ws=(${=L}); n=${#ws}; k=$(( (r-1) % n ))
  rot=(${ws[$((k+1)),-1]} ${ws[1,$k]})
  for w in $rot; do
    if (( r % 2 )); then vs=($V); else vs=(${(Oa)V}); fi
    for v in $vs; do echo "$v $($W/$v/exe $w | tail -1)"; done
  done
done | python3 -c "
import sys,collections
d=collections.OrderedDict()
for l in sys.stdin:
  p=l.split()
  if len(p)==3: d.setdefault((p[0],p[1]),[]).append(float(p[2]))
for (g,w),xs in sorted(d.items(),key=lambda t:(t[0][1],t[0][0])):
  s=sorted(xs); print('%-10s %-24s min %.2f med %.2f max %.2f  n=%d all: %s'%(g,w,s[0],s[len(s)//2],s[-1],len(s),' '.join('%.2f'%x for x in xs)))
"
for v in $V; do for w in ${=L}; do
  best_c=999999999999999
  for k in 1 2 3 4 5; do
    out=$( { /usr/bin/time -l $W/$v/exe $w 300 >/dev/null; } 2>&1 ); base=$( { /usr/bin/time -l $W/$v/exe $w 0 >/dev/null; } 2>&1 )
    i1=$(echo "$out" | awk '/instructions retired/{print $1}'); c1=$(echo "$out" | awk '/cycles elapsed/{print $1}')
    i0=$(echo "$base" | awk '/instructions retired/{print $1}'); c0=$(echo "$base" | awk '/cycles elapsed/{print $1}')
    c=$(( c1-c0 )); i=$(( i1-i0 )); if (( c < best_c )); then best_c=$c; best_i=$i; fi
  done
  printf "CNT %-10s %-24s %7.2f instr %6.2f cycles /op\n" $v $w $(( best_i*1.0/(300*200000) )) $(( best_c*1.0/(300*200000) ))
done; done
echo L2_AOT_FIN
