// Regression tests: a Derived queued in an outer flush round is not
// notified again after a nested batch pushes it (FR-20), and `until` on a
// lean cell fails when the cell is disposed.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('a nested batch in a listener does not notify a Derived twice', () {
    final x = Cell(0);
    final a = Cell(0);
    final d = Derived(() => a.state * 2);
    final calls = <int>[];
    d.addListener(() => calls.add(d.peek));
    x.addListener(() => batch(() => a.set(5)));
    batch(() {
      x.set(1);
      a.set(1);
      d.state;
    });
    expect(calls, [10]);
    expect(d.peek, 10);
  });

  test('until on a LeanIntCell fails when the cell is disposed', () async {
    final c = LeanIntCell(0);
    final f = Lucia.until(() => c.value > 5);
    c.dispose();
    await expectLater(
      f.timeout(const Duration(seconds: 2)),
      throwsA(isA<StateError>()),
    );
  });

  test('until on a LeanIntCell still completes when met', () async {
    final c = LeanIntCell(0);
    final f = Lucia.until(() => c.value > 5);
    c.value = 6;
    await f.timeout(const Duration(seconds: 2));
    c.dispose();
  });
}
