#!/bin/zsh
cd "$(dirname $0)"
LOCK=/private/tmp/claude-502/s/987936340861/scratchpad/bench.lock
until mkdir $LOCK 2>/dev/null; do sleep 5; done; trap 'rmdir $LOCK' EXIT
./build.sh > build.log 2>&1
LOOPS=3 runner/all.sh > all.log 2>&1
echo ALLDONE >> all.log
