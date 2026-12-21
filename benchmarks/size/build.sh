#!/bin/zsh
# usage: build.sh name [web-only]; builds apk + web under the shared bench lock
export PATH=$HOME/Toolkit/flutter/bin:$PATH
L=/private/tmp/claude-502/s/987936340861/scratchpad/bench.lock
n=$1; R=~/Desktop/Lucia/benchmarks/size; cd $R/$n
until mkdir $L 2>/dev/null; do sleep 5; done
trap 'rmdir $L' EXIT
if [ "$2" != web ]; then
  flutter build apk --release --split-per-abi --analyze-size --target-platform android-arm64 > ../out_$n.apk.txt 2>&1
  f=$(ls -t ~/.flutter-devtools/apk-code-size-analysis_*.json | head -1); cp $f ../json/$n.json
fi
flutter build web --release -o $R/webout/$n > ../out_$n.web.txt 2>&1
