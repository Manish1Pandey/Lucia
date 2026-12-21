// FIXED 2026-12-19 (core: Derived notifications deferred while a computation runs; F1: first listener
// not called for the catch-up recompute). This file now guards the fix: it must keep passing.
// Finding F2 from core_fuzz_soak_test (seed 20261219, op 15048 of the 100,000-op run): minimal repro.
//
// No cycle in the graph. When c changes, c notifies b first; b recomputes and reads a, which is
// stale; a recomputes and notifies ITS observers synchronously, in the middle of b's computation.
// One of them is d, which reads b, and b is still computing, so the read throws
// "Bad state: Derived<int> reads itself while computing." The error is reported to the zone as
// uncaught (in a Flutter app: FlutterError.onError / the crash reporter). d is corrected a moment
// later when a's notification reaches it, so values end right; the harm is the false error report
// and a wasted, aborted computation.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('fixed F2: diamond, no reentrant-read error, right value, one call', () {
    final errors = <Object>[];
    late Derived<int> d;
    var dCalls = 0;
    runZonedGuarded(() {
      final c = Cell<int>(0);
      final a = Derived<int>(() => c.state * 2);
      final b = Derived<int>(() => c.state + a.state); // reads c before a
      d = Derived<int>(() => a.state + b.state);
      b.addListener(() {}); // c's observers: b, then a (subscribed through b)
      d.addListener(() => dCalls++);
      expect(d.peek, 0);
      c.set(1); // a = 2, b = 3, d should become 5
    }, (error, _) => errors.add(error));
    // Seen with Lucia 0.8.0 (2026-12-19): 'errors=1 d=5 dCalls=1'.
    expect('errors=${errors.length} d=${d.peek} dCalls=$dCalls', 'errors=0 d=5 dCalls=1');
  });
}
