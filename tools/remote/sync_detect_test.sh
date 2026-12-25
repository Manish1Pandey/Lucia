#!/bin/zsh
# Checks that sync.sh finds pubspecs with absolute work-Mac paths ($HOME/...
# and the scratch folder), so they are pushed rewritten, not copied as is.
# Runs the exact grep command from sync.sh on scratch pubspecs. Light: no
# Flutter, no network. Usage: tools/remote/sync_detect_test.sh
set -u
HERE=${0:A:h}
line=$(grep -m1 'xargs grep -lE' $HERE/sync.sh) || { echo "FAIL: grep line not found in sync.sh"; exit 1; }
cmd=${${line#*xargs }%% 2>/dev/null*}
T=$(mktemp -d "${TMPDIR:-/private/tmp}/syncdetect.XXXXXX"); trap 'rm -rf $T' EXIT
mkdir -p $T/home $T/scratch $T/rel
printf 'dependencies:\n  foo:\n    path: %s/Desktop/foo\n' $HOME > $T/home/pubspec.yaml
printf 'dependencies:\n  foo:\n    path: /private/tmp/claude-502/x/foo\n' > $T/scratch/pubspec.yaml
printf 'dependencies:\n  foo:\n    path: ../foo\n' > $T/rel/pubspec.yaml
found=$(cd $T && print -l home/pubspec.yaml scratch/pubspec.yaml rel/pubspec.yaml | eval "xargs $cmd" 2>/dev/null)
fail=0
for want in home/pubspec.yaml scratch/pubspec.yaml; do
  [[ $'\n'$found$'\n' == *$'\n'$want$'\n'* ]] || { echo "FAIL: $want not detected"; fail=1; }
done
[[ $found == *rel/pubspec.yaml* ]] && { echo "FAIL: relative pubspec detected"; fail=1; }
(( fail )) || echo "PASS: sync.sh detects absolute-path pubspecs"
exit $fail
