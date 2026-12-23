#!/bin/zsh
# Benchmark folders keep snapshots of older Lucia code, each a package named
# like a real Lucia package (lucia, flutter_lucia). pub.dev's repository
# check needs one pubspec.yaml per package name in the repo, so a snapshot's
# pubspec is committed as pubspec.snapshot.yaml.
#
# Usage: tools/snapshots.sh restore
#   Writes pubspec.yaml next to every pubspec.snapshot.yaml (ignored by git),
#   so the benchmark apps that depend on a snapshot resolve. Run it once
#   after a clone; tools/remote/sync.sh runs it on the bench Mac.
set -e
cd ${0:A:h}/..
[[ $1 == restore ]] || { echo "usage: tools/snapshots.sh restore"; exit 2; }
n=0
for f in $(git ls-files '*pubspec.snapshot.yaml' 2>/dev/null || find . -name pubspec.snapshot.yaml); do
  t=${f:h}/pubspec.yaml
  cmp -s $f $t 2>/dev/null || { cp $f $t; n=$((n + 1)); }
done
echo "snapshots: $n pubspec.yaml written"
