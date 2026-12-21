// FIXED 2026-12-19 (core: Derived notifications deferred while a computation runs; F1: first listener
// not called for the catch-up recompute). This file now guards the fix: it must keep passing.
// Finding F1 from core_fuzz_soak_test (seed 20261219, op 30): minimal repro.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('fixed F1: addListener on a stale, read-before Derived does not call the new listener', () {
    final a = Cell<int>(6);
    final d = Derived<int>(() => a.state * 10);
    expect(d.peek, 60); // read once: cached, nobody subscribed
    a.set(2); // d is now stale (unwatched, so not recomputed)
    var calls = 0;
    d.addListener(() => calls++); // first listener: Lucia recomputes d (60 -> 20) and notifies
    expect(d.peek, 20);
    // Nothing changed after the listener was added, so it should not have been called.
    expect(calls, 0, reason: 'listener was called during addListener');
  });

  test('control: same with a fresh (never read) Derived does not call it', () {
    final a = Cell<int>(6);
    final d = Derived<int>(() => a.state * 10);
    a.set(2);
    var calls = 0;
    d.addListener(() => calls++);
    expect(calls, 0);
  });
}
