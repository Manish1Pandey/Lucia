#!/bin/zsh
# usage: tool/build.sh <outdir>   builds v/old and v/new: pure dart2js (j<v>) + Flutter web JS (f<v>), with source maps
cd "$(dirname $0)/.."; B=$1; mkdir -p $B
export PATH=${FLUTTER_BIN:-$PATH}
flutter pub get >/dev/null 2>&1 || { echo PUBGET FAIL; exit 1; }
D=-Ddart.vm.product=true
for v in old new; do
  cp v/$v/holders_pure.dart v/$v/holders_flutter.dart lib/
  mkdir -p $B/j$v; cp out/js/index.html $B/j$v/
  dart compile js -O4 $D -o $B/j$v/bench.js bin/bench_pure.dart 2>&1 | grep -iE "error" | head -5
  flutter build web --release -O4 --source-maps -t flutter_main/main.dart -o $B/f$v 2>&1 | grep -E "rror|Built" | head -5
done
