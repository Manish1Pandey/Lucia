#!/bin/zsh
# usage: tools/lean_size.sh   web JS + Android arm64 AOT size of the same app with the lucia lib before / after the lean cells (unused by the app)
cd "$(dirname $0)/.."; R=$PWD
for n in lucia_preln lucia_ln; do
  (cd $R/$n && flutter pub get >/dev/null 2>&1 && flutter build web --release -o $R/webout/$n >/dev/null 2>&1 && flutter build apk --release --split-per-abi --target-platform android-arm64 >/dev/null 2>&1) || echo "BUILD FAIL $n"
  js=$(stat -f %z $R/webout/$n/main.dart.js); gz=$(gzip -9c $R/webout/$n/main.dart.js | wc -c | tr -d ' ')
  so=$(unzip -l $R/$n/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk | awk '/libapp.so/{print $1}')
  echo "SIZE $n main.dart.js $js gz $gz libapp.so $so"
done
cmp -s $R/webout/lucia_preln/main.dart.js $R/webout/lucia_ln/main.dart.js && echo "JS IDENTICAL" || echo "JS DIFFERS"
echo SIZE_FIN
