#!/bin/zsh
# usage: tool/lean_aot.sh <rounds>   AOT rows 9/10 with the opt-in lean cells.
# Builds metal (no lean code) for v/prelean + v/lean (regression gate: Cell rows must not move)
# and metal_lean (same bench + LeanIntCell workloads) for v/lean, then runs every
# contender interleaved, one process per measurement, and CPU counters.
cd "$(dirname $0)/.."; H=$PWD
[[ -z $DART_SDK && -d /Users/Development/flutter ]] && export DART_SDK=/Users/Development/flutter/bin/cache/dart-sdk
export DART_SDK=${DART_SDK:-$(dirname $(dirname $(which flutter)))/bin/cache/dart-sdk}
(cd metal && tool/build.sh prelean lean) || exit 1
(cd metal_lean && tool/build.sh lean) || exit 1
WM=${TMPDIR:-/tmp}/metal_build_ww; WL=${TMPDIR:-/tmp}/metal_build_lean
G="create_Lucia set_Lucia append_Lucia"
L="create_LuciaLean create_ChangeNotifier create_ValueNotifier create_Lucia set_LuciaLean set_LuciaLeanAlways set_ChangeNotifier set_CNeq set_ValueNotifier set_Lucia set2_LuciaLean set2_LuciaLeanAlways set2_ChangeNotifier set2_CNeq set2_ValueNotifier set2_Lucia"
for r in $(seq $1); do
  for w in ${=G}; do for v in prelean lean; do echo "gate_$v $($WM/$v/exe $w | tail -1)"; done; done
  for w in ${=L}; do echo "leanprog $($WL/lean/exe $w | tail -1)"; done
done | python3 -c "
import sys,collections
d=collections.OrderedDict()
for l in sys.stdin:
  p=l.split()
  if len(p)==3: d.setdefault((p[0],p[1]),[]).append(float(p[2]))
for (g,w),xs in sorted(d.items(),key=lambda t:(t[0][1],t[0][0])):
  s=sorted(xs); print('%-14s %-24s min %.2f med %.2f max %.2f  all: %s'%(g,w,s[0],s[len(s)//2],s[-1],' '.join('%.2f'%x for x in xs)))
"
for w in ${=L}; do
  best_c=999999999999999
  for k in 1 2 3 4 5; do
    out=$( { /usr/bin/time -l $WL/lean/exe $w 300 >/dev/null; } 2>&1 ); base=$( { /usr/bin/time -l $WL/lean/exe $w 0 >/dev/null; } 2>&1 )
    i1=$(echo "$out" | awk '/instructions retired/{print $1}'); c1=$(echo "$out" | awk '/cycles elapsed/{print $1}')
    i0=$(echo "$base" | awk '/instructions retired/{print $1}'); c0=$(echo "$base" | awk '/cycles elapsed/{print $1}')
    c=$(( c1-c0 )); i=$(( i1-i0 )); if (( c < best_c )); then best_c=$c; best_i=$i; fi
  done
  printf "CNT %-24s %7.2f instr %6.2f cycles /op\n" $w $(( best_i*1.0/(300*200000) )) $(( best_c*1.0/(300*200000) ))
done
echo LEAN_AOT_FIN
