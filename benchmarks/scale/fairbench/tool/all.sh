#!/bin/zsh
# usage: tool/all.sh <rounds>   build both methods into build/fb (not copied back), then run
cd "$(dirname $0)/.."; B=$PWD/build/fb; rm -rf $B
tool/build.sh $B && tool/run.sh $B ${1:-5}
