#!/bin/zsh
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"; . "$LUCIA_ROOT/tools/remote/machines.sh"
# Retry wrapper: drive_size.sh TAG APPS KINDS  -> runs size_remote.sh on the bench Mac until it actually runs,
# then copies ~/lucia-bench/tmp/websize/TAG back to ~/Desktop/Lucia/benchmarks/size/webout/websize/TAG (sizes + info json + maps).
R=${LB_RUN:-~/Desktop/Lucia/tools/remote/run.sh}
for i in {1..12}; do
  $R --bench lucia-size/lucia ../tools/size_remote.sh "$@"; rc=$?
  [[ $rc == 75 || $rc == 70 || $rc == 3 ]] || break
  echo "[drive] retry $i after rc=$rc"; sleep 15
done
mkdir -p ~/Desktop/Lucia/benchmarks/size/webout/websize/$1
rsync -a -e "ssh -o BatchMode=yes -o HostKeyAlias=$LUCIA_BENCH_ALIAS" --include '*/' --include 'sizes.txt' --include '*.info.json' --include 'main.dart.js' --include 'main.dart.js.map' --include 'apk.json' --include '*.log' --exclude '*' $LUCIA_BENCH_SSH:lucia-bench/tmp/websize/$1/ ~/Desktop/Lucia/benchmarks/size/webout/websize/$1/
echo "[drive] rc=$rc"; cat ~/Desktop/Lucia/benchmarks/size/webout/websize/$1/*/sizes.txt
