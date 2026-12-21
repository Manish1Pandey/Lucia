// FIXED 2026-12-19 (core: Derived notifications deferred while a computation runs; F1: first listener
// not called for the catch-up recompute). This file now guards the fix: it must keep passing.
// Finding F2, worse consequence: an Effect is left with old values for good.
// Found by f2_small_graph_search_test.dart (smallest of 3 stale graphs in 50,000), after the core
// fuzz (seed 20261219, op 140372 of 200,000 ops) hit an effect that saw [7, 1] for values [5, 1].
//
// c0 changes; while d1 recomputes it pulls the stale d0, whose synchronous notification runs the
// first effect in the middle of d1's computation; the effect reads d1 ("reads itself while
// computing"), aborts, and its tracker drops the sources it had not read yet (d3, d2). When d3
// and d2 change a moment later the effect no longer follows them: it keeps the old values.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('fixed F2: effect follows every change (no reentrant-read error, no dropped deps)', () {
    final errors = <Object>[];
    var seen0 = <int>[];
    late Cell<int> c0;
    late Derived<int> d1, d2, d3;
    runZonedGuarded(() {
      c0 = Cell<int>(0);
      final d0 = Derived<int>(() => c0.state + c0.state + 1);
      d1 = Derived<int>(() => c0.state + d0.state + 2);
      d2 = Derived<int>(() => d1.state + d1.state + 3);
      d3 = Derived<int>(() => d0.state + d2.state + c0.state + 4);
      d1.addListener(() {});
      Effect(() => seen0 = [d1.state, d3.state, d2.state]);
      Effect(() => [d1.state, d3.state]);
      c0.set(4);
    }, (error, _) => errors.add(error));
    final now = [d1.peek, d3.peek, d2.peek];
    final first = 'errors=${errors.length} seen0=$seen0 values=$now';
    // The next change of c0: the same reentrant read happens again.
    runZonedGuarded(() => c0.set(5), (error, _) => errors.add(error));
    final later = [d1.peek, d3.peek, d2.peek];
    // Seen with Lucia 0.8.0 (2026-12-19):
    // 'errors=2 seen0=[15, 26, 9] values=[15, 50, 33] | then seen0=[18, 53, 33] values=[18, 59, 39]'
    // (wrong again after the next change too: the effect shows a d3 and d2 that never existed together
    // with that d1).
    expect('$first | then seen0=$seen0 values=$later',
        'errors=0 seen0=$now values=$now | then seen0=$later values=$later');
  });
}
