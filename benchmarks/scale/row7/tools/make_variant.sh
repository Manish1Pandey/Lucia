#!/bin/zsh
# make_variant.sh <state-tag>  -> v_<tag>/{lucia,bench}
set -e; cd ${0:A:h}/..
t=$1; v=v_$t
rm -rf $v; mkdir -p $v/lucia
cp template/lucia/pubspec.yaml $v/lucia/
cp -R base_lib $v/lucia/lib
rm -rf $v/lucia/lib/src/core; mkdir $v/lucia/lib/src/core
cp states/$t/core.dart $v/lucia/lib/src/core.dart
cp states/$t/core/*.dart $v/lucia/lib/src/core/
# files that exist in base but no longer/never in this state's part list are harmless (not parts)
cp -R template/bench $v/bench
