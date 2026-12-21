#!/bin/zsh
# usage: tool/build.sh <variant>...  (run from metal/). Builds the AOT exe for each variant
# (variants/<v>/lib = a copy of packages/lucia/lib, edited) into $W/<v>/exe and writes
# the disassembly of the hot functions to out/<v>.dis.
set -e
M=$PWD
W=${TMPDIR:-/tmp}/metal_build_l2
SDK=${DART_SDK:-/Users/Development/flutter/bin/cache/dart-sdk}
mkdir -p out $W
for v in "$@"; do
  d=$W/$v; rm -rf $d; mkdir -p $d/bin
  cp bin/b.dart $d/bin/b.dart
  printf 'name: b_%s\npublish_to: none\nenvironment:\n  sdk: ^3.14.0\ndependencies:\n  lucia:\n    path: %s\n' $v $M/../v/$v > $d/pubspec.yaml
  (cd $d && dart pub get --offline >/dev/null 2>&1 || (cd $d && dart pub get >/dev/null))
  (cd $d && dart compile exe bin/b.dart -o exe 2>&1 | grep -iv "^Generated\|^Info" || true)
  (cd $d && $SDK/bin/dartaotruntime $SDK/bin/snapshots/gen_kernel_aot.dart.snapshot --platform $SDK/lib/_internal/vm_platform_product.dill --aot --tfa -Ddart.vm.product=true --packages .dart_tool/package_config.json -o k.dill bin/b.dart >/dev/null \
    && $SDK/bin/utils/gen_snapshot --snapshot-kind=app-aot-assembly --assembly=out.S k.dill \
    && cc -c out.S -o out.o && objdump -d --no-show-raw-insn out.o > out.dis)
  # hot functions only
  awk '/^[0-9a-f]+ <(setCell|setCN|setCNeq|setVN|createCell|createCN|createVN|appendCell|appendCN|appendInt|append2|IntListCell|_ListCell|Cell\.|Cell\._|_StoreCore|_Base\.|Store\.|_ListCell\.add|ListCell\.add|ListCell\.|_ListBase|_Many|ValueNotifier|CounterModel|ItemsModel|ChangeNotifier|_callListener|_callObserver|stub AllocateObject|new |_IntCell|Lean|_Lean|setLean|createLean|set2)/{p=1} /^$/{p=0} p' $d/out.dis > out/$v.dis
  echo "$v: $(wc -l < out/$v.dis) lines of hot asm, exe $(stat -f %z $d/exe) B"
done
