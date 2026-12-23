#!/bin/zsh
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"; . "$LUCIA_ROOT/tools/remote/machines.sh"
# Mirror the Lucia bench folders to the remote Mac under ~/lucia-bench/Desktop/<name>.
# Usage: sync.sh [--pub-get]   (--pub-get: pub get at workspace root + every app folder)
# - --delete-after acts only inside the remote target folders.
# - Generated/remote-only paths are excluded from transfer AND delete: build/, .dart_tool/,
#   test/_*/, results/, *.pre_*, machine-local Android/Xcode files, and the files Flutter
#   writes on each build (Flutter/ephemeral/ with the SwiftPM plugin packages, the plugin
#   registrants): deleting those mid-build broke iOS/macOS builds. Remote-generated *.g.dart
#   files are protected from delete (local *.g.dart are still copied).
# - pubspec.yaml files with absolute work-Mac paths are not rsynced; a rewritten copy is
#   written on the remote and swapped in atomically only when its content changes.
# - Concurrent syncs from several run.sh calls are serialised by a local lock.
set -e
HERE=${0:A:h}
REMOTE=$LUCIA_BENCH_SSH
SSHOPTS=(-o BatchMode=yes -o HostKeyAlias=$LUCIA_BENCH_ALIAS -o ControlMaster=auto -o ControlPath=/tmp/lb-cm-%C -o ControlPersist=15m)
RB=/Users/${LUCIA_BENCH_SSH%@*}/lucia-bench   # the bench Mac home, not this one
FOLDERS=(Lucia)   # the whole repo; pubspec path deps are relative, so they resolve on the remote
# net_bench depends on a scratch copy of lucia; mirror it too if it still exists.
NETWS=/private/tmp/claude-502/s/987936340861/scratchpad/netws/lucia
REWRITE=(-e "s#/private/tmp/claude-502/s/987936340861/scratchpad/netws/lucia#$RB/extra/netws/lucia#g"
         -e "s#$HOME/Desktop/#$RB/Desktop/#g")
EXCL=(--exclude .git/ --filter=':- .gitignore' --exclude build/ --exclude .dart_tool/ --exclude 'test/_*/' --exclude 'tool/_*/' --exclude results/ --exclude '*.pre_*'
      --exclude .gradle/ --exclude .kotlin/ --exclude local.properties --exclude Generated.xcconfig
      --exclude flutter_export_environment.sh --exclude .flutter-plugins-dependencies --exclude .flutter-plugins
      --exclude Pods/ --exclude 'Flutter/ephemeral/' --exclude 'flutter/ephemeral/' --exclude 'GeneratedPluginRegistrant.*'
      --exclude 'generated_plugin_registrant.*' --exclude node_modules/ --exclude .idea/ --exclude .DS_Store --exclude '/lucia-size/webout/'
      -f 'P *.g.dart')

# local lock (stale after the holder dies)
LK=$HERE/.sync.lock
until mkdir $LK 2>/dev/null; do
  p=$(cat $LK/pid 2>/dev/null); [[ -n $p ]] && ! kill -0 $p 2>/dev/null && rm -rf $LK
  sleep 1
done
echo $$ > $LK/pid; trap 'rm -rf $LK' EXIT INT TERM HUP

# pubspecs with absolute paths: excluded from rsync, pushed rewritten
ABS=()
for f in $FOLDERS; do
  ABS+=($(cd $HOME/Desktop && find $f \( -name build -o -name .dart_tool -o -name node_modules \) -prune -o -name pubspec.yaml -print \
          | xargs grep -lE '$HOME/|/private/tmp/claude-502/' 2>/dev/null || true))
done
AEXCL=(); for a in $ABS; do AEXCL+=(--exclude "/$a"); done

ssh $SSHOPTS $REMOTE "mkdir -p $RB/Desktop $RB/extra $RB/bin"
rsync -a --delete-after $EXCL $AEXCL -e "ssh ${SSHOPTS[*]}" \
  $(for f in $FOLDERS; do echo $HOME/Desktop/$f; done) $REMOTE:$RB/Desktop/
[[ -d $NETWS ]] && rsync -a --delete-after $EXCL -e "ssh ${SSHOPTS[*]}" $NETWS $REMOTE:$RB/extra/netws/
rsync -a -e "ssh ${SSHOPTS[*]}" $HERE/env.sh $REMOTE:$RB/env.sh
# Snapshot pubspecs are committed as pubspec.snapshot.yaml; write the
# pubspec.yaml the benchmark apps resolve (rsync leaves ignored files alone).
ssh $SSHOPTS $REMOTE "cd $RB/Desktop/Lucia && zsh tools/snapshots.sh restore >/dev/null"
rsync -a --delete-after -e "ssh ${SSHOPTS[*]}" $HERE/remote/ $REMOTE:$RB/bin/
for a in $ABS; do
  sed $REWRITE $HOME/Desktop/$a | ssh $SSHOPTS $REMOTE "t=$RB/Desktop/$a.lbtmp; cat > \$t; cmp -s \$t $RB/Desktop/$a && rm -f \$t || mv -f \$t $RB/Desktop/$a"
done

if [[ $1 == --pub-get ]]; then
  ssh $SSHOPTS $REMOTE "source $RB/env.sh; cd $RB/Desktop; \
    for d in \$(find . \( -name build -o -name .dart_tool -o -name node_modules -o -name ios -o -name macos -o -name android -o -name snapshot -o -name snapshot_before \) -prune -o -name pubspec.yaml -print | xargs -n1 dirname | sort); do \
      case \$d in ./lucia/*) continue;; esac; \
      grep -q '^resolution: workspace' \$d/pubspec.yaml && continue; \
      echo \"== pub get \$d\"; (cd \$d && flutter pub get >$RB/pubget.log 2>&1 && echo ok || { echo FAILED; tail -5 $RB/pubget.log; }); \
    done"
fi
echo "sync done"
