#!/bin/zsh
# One batched bench: AOT (metal: base / eqsw / best) then web (wasm + js variants vs Provider).
cd "$(dirname $0)"; mkdir -p results
W=${TMPDIR:-/tmp}/metal_build
( cd metal && tool/build.sh base eqsw0 eqsw best 2>&1 | tail -6
  for f in eqsw best; do echo "dis diff eqsw0 vs $f: $(diff out/eqsw0.dis out/$f.dis | grep -c '^[<>]') lines"; done
  cp out/*.dis ../results/ 2>/dev/null
  COUNTERS=1 tool/bench.sh 7 "set_Lucia set_ChangeNotifier set_CNeq set_ValueNotifier create_Lucia create_ChangeNotifier create_ValueNotifier append_Lucia append_ChangeNotifier" base eqsw best ) 2>&1 | tee results/aot.txt
SKIPWAT=1 ./bench.sh 5 v0 v1 v7 v7e v7b 2>&1 | tee results/web.txt
