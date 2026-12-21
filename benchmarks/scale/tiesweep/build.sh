#!/bin/zsh
# Compile everything (run under the bench lock). Product define = what a release web build sets.

cd "$(dirname $0)"
D=-Ddart.vm.product=true
dart compile js -O4 $D -o out/js/bench.js bin/bench_pure.dart
dart compile wasm -O2 $D -o out/wasm/bench.wasm bin/bench_pure.dart
flutter build web --release -O4 -t flutter_main/main.dart -o $PWD/out/fjs 2>&1 | tail -5
flutter build web --release --wasm -O2 -t flutter_main/main.dart -o $PWD/out/fwasm 2>&1 | tail -5
