#!/bin/zsh
cd ~/Desktop/Lucia/benchmarks/size
./build.sh baseline web
for n in lucia getx provider riverpod bloc mobx signals redux; do ./build.sh $n; done
echo ALLDONE > done.txt
