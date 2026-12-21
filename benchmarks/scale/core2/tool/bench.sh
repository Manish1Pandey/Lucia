#!/bin/zsh
# usage: tool/bench.sh <rounds> <workloads> <variant>...   (after tool/build.sh)
# Interleaved, one process per measurement; prints min and all values per variant/workload.
# Also CPU counters (instructions/cycles per op) when COUNTERS=1.
W=${TMPDIR:-/tmp}/metal_build_core2
rounds=$1; shift; works=(${=1}); shift
for r in $(seq $rounds); do
  for w in $works; do for v in "$@"; do
    echo "$v $( $W/$v/exe $w | tail -1)"
  done; done
done | awk '{k=$1" "$2; if(!(k in m)||$3<m[k])m[k]=$3; a[k]=a[k]" "$3} END{for(k in m)print k": min "m[k]"   all:"a[k]}' | sort -k2,2 -k1,1
if [ -n "$COUNTERS" ]; then
  for w in $works; do for v in "$@"; do
    reps=300; best_c=999999999999999
    for k in 1 2 3 4 5; do
      out=$( { /usr/bin/time -l $W/$v/exe $w $reps >/dev/null; } 2>&1 )
      base=$( { /usr/bin/time -l $W/$v/exe $w 0 >/dev/null; } 2>&1 )
      i1=$(echo "$out" | awk '/instructions retired/{print $1}'); c1=$(echo "$out" | awk '/cycles elapsed/{print $1}')
      i0=$(echo "$base" | awk '/instructions retired/{print $1}'); c0=$(echo "$base" | awk '/cycles elapsed/{print $1}')
      c=$(( c1-c0 )); i=$(( i1-i0 ))
      if (( c < best_c )); then best_c=$c; best_i=$i; fi
    done
    nn=$(( reps * 200000 ))
    printf "CNT %-8s %-22s %7.2f instr %6.2f cycles /op\n" $v $w $(( best_i*1.0/nn )) $(( best_c*1.0/nn ))
  done; done
fi
