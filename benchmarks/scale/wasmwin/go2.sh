#!/bin/zsh
cd "$(dirname $0)"; mkdir -p results
( cd metal && tool/build.sh v0 vN vC 2>&1 | tail -3; echo "dis diff v0 vs vC: $(diff out/v0.dis out/vC.dis | grep -c '^[<>]') lines"
  tool/bench.sh 7 "set_Lucia setv_Lucia set_ChangeNotifier set_ValueNotifier create_Lucia create_ChangeNotifier create_ValueNotifier append_Lucia append_ChangeNotifier" v0 vN vC ) 2>&1 | tee results/aot2.txt
LIBS="Lucia LuciaV" SKIPWAT=1 ./bench.sh 5 v0 vN vB vC vD 2>&1 | tee results/web2.txt
