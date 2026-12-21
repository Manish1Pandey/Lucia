#!/bin/zsh
# Per-platform release size of one size app (run on the bench Mac through run.sh --bench).
# usage: size_all.sh <lib> [platform...]   platforms: apk aab ios macos web wasm (default: all)
# Writes sizes/<lib>/sizes.txt (key=value bytes) and copies the web payload files
# (main.dart.js, main.dart.wasm, main.dart.mjs) to sizes/<lib>/ for brotli on the work Mac.
set -u
R=${0:A:h}; n=$1; shift
P=(${@:-apk aab ios macos web wasm})
cd $R/$n || exit 4
O=$R/sizes/$n; mkdir -p $O
S=$O/sizes.txt; touch $S
put() { grep -v "^$1=" $S > $S.tmp; echo "$1=$2" >> $S.tmp; mv $S.tmp $S; }
fsize() { stat -f %z "$1"; }
dsize() { find "$1" -type f -exec stat -f %z {} + | awk '{s+=$1} END {print s}'; }
gz() { gzip -9 -c "$1" | wc -c | tr -d ' '; }
log() { echo "[size $n] $*"; }
flutter --version | head -1
flutter pub get >/dev/null 2>&1 || { log "pub get failed"; exit 5; }
for p in $P; do
  t0=$SECONDS
  case $p in
  apk)
    flutter build apk --release --split-per-abi > $O/build_apk.txt 2>&1 || { log "apk build failed"; tail -20 $O/build_apk.txt; continue; }
    for abi in arm64-v8a armeabi-v7a x86_64; do
      f=build/app/outputs/flutter-apk/app-$abi-release.apk
      [[ -f $f ]] && put apk_$abi $(fsize $f) && put apk_${abi}_libapp $(unzip -l $f "lib/$abi/libapp.so" | awk 'NR==4{print $1}')
    done ;;
  aab)
    flutter build appbundle --release > $O/build_aab.txt 2>&1 || { log "aab build failed"; tail -20 $O/build_aab.txt; continue; }
    f=build/app/outputs/bundle/release/app-release.aab
    put aab $(fsize $f)
    put aab_arm64_libapp_compressed $(unzip -v $f "base/lib/arm64-v8a/libapp.so" | awk 'NR==4{print $3}') ;;
  ios)
    flutter build ios --release --no-codesign > $O/build_ios.txt 2>&1 || { log "ios build failed"; tail -20 $O/build_ios.txt; continue; }
    a=build/ios/iphoneos/Runner.app
    put ios_runner_app $(dsize $a)
    put ios_app_framework $(dsize $a/Frameworks/App.framework)
    put ios_app_binary $(fsize $a/Frameworks/App.framework/App)
    z=${TMPDIR:-/tmp}/lb_ios_$n.zip; rm -f $z; (cd build/ios/iphoneos && zip -qr -9 $z Runner.app); put ios_runner_app_zip $(fsize $z); rm -f $z ;;
  macos)
    flutter build macos --release > $O/build_macos.txt 2>&1 || { log "macos build failed"; tail -20 $O/build_macos.txt; continue; }
    a=$(ls -d build/macos/Build/Products/Release/*.app | head -1)
    put macos_app $(dsize $a)
    put macos_app_framework $(dsize $a/Contents/Frameworks/App.framework)
    put macos_app_binary $(fsize $(readlink -f $a/Contents/Frameworks/App.framework/App)) ;;
  web)
    flutter build web --release -o build/webout_js > $O/build_web.txt 2>&1 || { log "web build failed"; tail -20 $O/build_web.txt; continue; }
    f=build/webout_js/main.dart.js
    put web_js $(fsize $f); put web_js_gz $(gz $f); cp $f $O/main.dart.js ;;
  wasm)
    flutter build web --release --wasm -o build/webout_wasm > $O/build_wasm.txt 2>&1 || { log "wasm build failed"; tail -20 $O/build_wasm.txt; continue; }
    d=build/webout_wasm
    put wasm_wasm $(fsize $d/main.dart.wasm); put wasm_wasm_gz $(gz $d/main.dart.wasm)
    put wasm_mjs $(fsize $d/main.dart.mjs); put wasm_mjs_gz $(gz $d/main.dart.mjs)
    cp $d/main.dart.wasm $O/main.dart.wasm; cp $d/main.dart.mjs $O/main.dart.mjs ;;
  esac
  log "$p done in $((SECONDS-t0)) s"
done
put flutter_version "$(flutter --version | head -1 | tr ' ' '_')"
cat $S
