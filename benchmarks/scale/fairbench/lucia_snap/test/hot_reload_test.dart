// Hot reload support: debugReassembleDerived() recomputes live Derived
// values. `factor` stands in for code changed by a hot reload: the compute
// calls a named function, which a reload swaps.
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugReassembleDerived;
import 'package:flutter_test/flutter_test.dart';

var factor = 2;
int scaled(int v) => v * factor;

void main() {
  setUp(() => factor = 2);

  test('a watched Derived recomputes and notifies once', () {
    final c = Cell(3);
    var computes = 0;
    final d = Derived(() {
      computes++;
      return scaled(c.state);
    });
    var notified = 0;
    d.addListener(() => notified++);
    expect(d.state, 6);
    factor = 3;
    debugReassembleDerived();
    expect(notified, 1);
    expect(d.state, 9);
    expect(computes, 2);
    // Still subscribed to its source after the recompute.
    c.set(4);
    expect(d.state, 12);
    expect(notified, 2);
  });

  test('an unchanged result does not notify', () {
    final c = Cell(3);
    final d = Derived(() => scaled(c.state));
    var notified = 0;
    d.addListener(() => notified++);
    expect(d.state, 6);
    debugReassembleDerived();
    expect(notified, 0);
    expect(d.state, 6);
  });

  test('an unwatched Derived recomputes on its next read', () {
    final c = Cell(3);
    var computes = 0;
    final d = Derived(() {
      computes++;
      return scaled(c.state);
    });
    expect(d.state, 6);
    factor = 3;
    debugReassembleDerived();
    expect(computes, 1, reason: 'no work until read');
    expect(d.state, 9);
    expect(computes, 2);
  });

  test('a chain of Derived values ends consistent', () {
    final c = Cell(1);
    final a = Derived(() => scaled(c.state));
    final b = Derived(() => a.state + 100);
    var seen = 0;
    b.addListener(() => seen = b.state);
    expect(b.state, 102);
    factor = 5;
    debugReassembleDerived();
    expect(b.state, 105);
    expect(seen, 105);
  });

  test('disposed and never-read Derived values are skipped', () {
    final c = Cell(1);
    var computes = 0;
    final unread = Derived(() {
      computes++;
      return c.state;
    });
    final disposed = Derived(() {
      computes++;
      return c.state;
    });
    expect(disposed.state, 1);
    disposed.dispose();
    debugReassembleDerived();
    expect(computes, 1);
    expect(unread.state, 1);
  });

  test('new code that throws reaches the reader, not the reload', () {
    final c = Cell(1);
    final d = Derived(() {
      if (factor == 0) throw StateError('broken');
      return scaled(c.state);
    });
    var notified = 0;
    d.addListener(() => notified++);
    expect(d.state, 2);
    factor = 0;
    expect(debugReassembleDerived, returnsNormally);
    expect(notified, 1);
    expect(() => d.state, throwsStateError);
    factor = 4;
    expect(d.state, 4);
  });
}
