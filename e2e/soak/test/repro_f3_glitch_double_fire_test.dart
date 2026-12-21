// FIXED 2026-12-19 (core: Derived notifications deferred while a computation runs; F1: first listener
// not called for the catch-up recompute). This file now guards the fix: it must keep passing.
// Finding F3 from core_fuzz_soak_test (seeds 3 and 5 of the 3,000,000-op runs: "listener fired 2
// times" for one change, no batch); minimized by f3_small_graph_search_test.dart. Same root as F2,
// without the exception: while d1 recomputes it pulls the stale d0, whose synchronous notification
// recomputes d3 in the middle of d1's computation. d3 reads d2, which still looks fresh because its
// source d1 has not finished, so d3 is computed from a mix of new d0 and old d2: a value that never
// existed (a glitch). d3's listener is called with it, then again with the right value.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('fixed F3: one change, the listener fires once with the right value (no glitch)', () {
    final c = Cell<int>(0);
    final d0 = Derived<int>(() => c.state % 3);
    final d1 = Derived<int>(() => (c.state + d0.state) % 5); // reads c before d0
    final d2 = Derived<int>(() => d1.state);
    final d3 = Derived<int>(() => d0.state + d2.state);
    d1.addListener(() {}); // c's observers: d1, then d0 (subscribed through d1)
    final seen = <int>[];
    d3.addListener(() => seen.add(d3.peek));
    c.set(10); // d0 = 1, d1 = 1, d2 = 1, d3 = 2
    // Seen with Lucia 0.8.0 (2026-12-19): seen = [1, 2] (1 is d0 new + d2 old: never a real state).
    expect(seen, [2]);
  });
}
