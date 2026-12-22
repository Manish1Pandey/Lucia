#!/bin/zsh
# usage: tool/r27_paired.sh <rounds> [skipbuild]
# Row 27 paired: one Flutter web wasm build (the row's build), then <rounds> page loads, each in a
# fresh headless Chrome running lib/harness.dart runPaired: PP passes (default 40) after 5 warm-up
# passes, each pass disposing DR x 10,000 stores (default DR=10, the row's 100,000) of every
# library in LIBS back to back, start rotated by one per pass.
# Prints "r<round> PASS <pass> <lib> <ms>" for benchmarks/comparison/tool/pass_paired_summary.py.
cd "$(dirname $0)/.."; B=$PWD/build/r27p; R=${1:-6}
export PATH=${FLUTTER_BIN:-$PATH} PAGE_TIMEOUT=${PAGE_TIMEOUT:-600}
if [[ $2 != skipbuild ]]; then
  rm -rf $B; mkdir -p $B
  flutter pub get >/dev/null 2>&1 || { echo PUBGET FAIL; exit 1; }
  flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $B/fwasm 2>&1 | grep -E "rror|Built" | head -5
fi
for r in $(seq 0 $((R-1))); do
  out=$(QS="pair=${LIBS:-Lucia,Provider,GetX}&pp=${PP:-40}&drounds=${DR:-10}" python3 runner/run.py $B/fwasm x)
  echo "$out" | python3 -c "
import sys,json
t=sys.stdin.read().strip()
try: d=json.loads(t)['paired']
except Exception: print('r$r FAIL', t[:300]); sys.exit()
for lib,xs in d.items():
  for k,v in enumerate(xs): print('r$r PASS %d %s %.3f'%(k,lib,v))"
done
echo FIN
