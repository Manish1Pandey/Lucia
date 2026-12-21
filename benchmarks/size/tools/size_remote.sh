#!/bin/zsh
# Remote size build for the lucia-size apps (run via lucia-bench-remote/run.sh --bench lucia-size/lucia ../tools/size_remote.sh TAG APPS KINDS)
#   TAG   output folder name under ~/lucia-bench/tmp/websize/
#   APPS  comma list, e.g. baseline,lucia
#   KINDS comma list of: web (plain release js), info (js with --source-maps --dump-info), wasm, apk
# Writes sizes.txt + artefacts to ~/lucia-bench/tmp/websize/TAG/<app>/ (outside the synced tree).
TAG=$1; APPS=(${(s:,:)2}); KINDS=(${(s:,:)3})
R=${0:A:h:h}; O=~/lucia-bench/tmp/websize/$TAG
for a in $APPS; do
  if [[ $a == exp ]]; then zsh $R/exp/run.sh; continue; fi
  d=$O/$a; rm -rf $d; mkdir -p $d; cd $R/$a || exit 4
  # lucia_before = the same app against the snapshot in _snap_before: keep its app code identical
  [[ $a == *_before ]] && cp $R/${a%_before}/lib/*.dart lib/
  [[ -f pubspec.lock && -d .dart_tool ]] || flutter pub get >/dev/null 2>&1
  for k in $KINDS; do
    case $k in
      web) flutter build web --release -o $d/web >$d/web.log 2>&1 || { tail -30 $d/web.log; exit 1; }
           echo "web_js=$(wc -c <$d/web/main.dart.js | tr -d ' ')" >>$d/sizes.txt
           echo "web_js_gz=$(gzip -9 -c $d/web/main.dart.js | wc -c | tr -d ' ')" >>$d/sizes.txt ;;
      info) flutter build web --release --source-maps --dump-info -o $d/info >$d/info.log 2>&1 || { tail -30 $d/info.log; exit 1; }
           echo "info_js=$(wc -c <$d/info/main.dart.js | tr -d ' ')" >>$d/sizes.txt ;;
      wasm) flutter build web --release --wasm -o $d/wasm >$d/wasm.log 2>&1 || { tail -30 $d/wasm.log; exit 1; }
           echo "wasm_wasm=$(wc -c <$d/wasm/main.dart.wasm | tr -d ' ')" >>$d/sizes.txt
           echo "wasm_wasm_gz=$(gzip -9 -c $d/wasm/main.dart.wasm | wc -c | tr -d ' ')" >>$d/sizes.txt
           echo "wasm_mjs=$(wc -c <$d/wasm/main.dart.mjs | tr -d ' ')" >>$d/sizes.txt ;;
      apk) rm -f ~/.flutter-devtools/apk-code-size-analysis_*.json
           flutter build apk --release --split-per-abi --analyze-size --target-platform android-arm64 >$d/apk.log 2>&1 || { tail -30 $d/apk.log; exit 1; }
           cp $(ls -t ~/.flutter-devtools/apk-code-size-analysis_*.json | head -1) $d/apk.json
           python3 - $d/apk.json >>$d/sizes.txt <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
def tot(n): return sum(tot(c) for c in n['children']) if n.get('children') else n.get('value',0)
def find(n,name):
    if n['n']==name: return n
    for c in n.get('children',[]):
        r=find(c,name)
        if r: return r
print('aot=%d'%tot(find(d,'libapp.so (Dart AOT)'))); print('apk_content=%d'%tot(d))
PY
           ;;
    esac
  done
  echo "== $a"; cat $d/sizes.txt
done
