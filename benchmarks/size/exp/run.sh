#!/bin/zsh
# compile each bin/*.dart with dart2js -O4 (release defines) and report which MARK_ strings survive
mkdir -p ~/lucia-bench/tmp/websize/exp; cd ${0:A:h}
for f in bin/*.dart; do n=${f:t:r}
  dart compile js -O4 -Ddart.vm.product=true -o ~/lucia-bench/tmp/websize/exp/$n.js $f >/dev/null 2>&1 || { echo "$n: COMPILE FAILED"; dart compile js -O4 -o /dev/null $f 2>&1 | tail -5; continue; }
  echo "$n: $(wc -c < ~/lucia-bench/tmp/websize/exp/$n.js | tr -d ' ') bytes; marks: $(grep -o 'MARK_[A-Z0-9_]*' ~/lucia-bench/tmp/websize/exp/$n.js | sort -u | tr '\n' ' ')"
done
