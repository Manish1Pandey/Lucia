import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  group('a Derived read inside a batch notifies once when it ends (FR-20)',
      () {
    test('read, then its source changes again', () {
      final a = Cell(0);
      final d = Derived(() => a.state * 2);
      final calls = <int>[];
      d.addListener(() => calls.add(d.peek));
      batch(() {
        a.set(1);
        d.state;
        a.set(2);
      });
      expect(calls, [4]);
      a.set(3);
      expect(calls, [4, 6]);
    });

    test('read with no later change still notifies once', () {
      final a = Cell(0);
      final d = Derived(() => a.state * 2);
      final calls = <int>[];
      d.addListener(() => calls.add(d.peek));
      batch(() {
        a.set(1);
        d.state;
      });
      expect(calls, [2]);
    });

    test('a chain of Deriveds, each read partway through', () {
      final a = Cell(0);
      final d = Derived(() => a.state + 1);
      final e = Derived(() => d.state * 10);
      final calls = <String>[];
      d.addListener(() => calls.add('d${d.peek}'));
      e.addListener(() => calls.add('e${e.peek}'));
      batch(() {
        a.set(1);
        e.state;
        a.set(2);
      });
      expect(calls, unorderedEquals(['d3', 'e30']));
    });

    test('an Effect pulls it while the batch end is being sent', () {
      final a = Cell(0);
      final d = Derived(() => a.state * 2);
      final calls = <int>[];
      final e = Effect(() {
        a.state;
        d.state;
      });
      d.addListener(() => calls.add(d.peek));
      batch(() {
        a.set(1);
        d.state;
        a.set(2);
      });
      expect(calls, [4]);
      e.dispose();
    });

    test('stream gets one event', () async {
      final a = Cell(0);
      final d = Derived(() => a.state * 2);
      final events = <int>[];
      final sub = d.stream.listen(events.add);
      batch(() {
        a.set(1);
        d.state;
        a.set(2);
      });
      await Future<void>.delayed(Duration.zero);
      expect(events.where((v) => v == 4).length, 1);
      await sub.cancel();
    });
  });
}
