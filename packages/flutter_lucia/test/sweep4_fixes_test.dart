import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class _Host extends StatelessWidget {
  const _Host(this.id, this.cells, this.log, {this.seen});
  final int id;
  final List<Cell<int>> cells;
  final List<int> log;
  final List<(int, int)>? seen;
  @override
  Widget build(BuildContext context) => React<int>(
        watch: (_) => cells[id].state,
        when: (was, now) {
          seen?.add((was, now));
          return true;
        },
        then: (_, v) => log.add(v),
        child: const SizedBox(),
      );
}

void main() {
  testWidgets('React compares with the new watch value after a switch',
      (tester) async {
    final a = Cell(1), b = Cell(5);
    final log = <int>[];
    final seen = <(int, int)>[];
    await tester.pumpWidget(_Host(0, [a, b], log, seen: seen));
    await tester.pumpWidget(_Host(1, [a, b], log, seen: seen));
    expect(log, isEmpty); // not for the switch itself
    b.set(1); // 5 -> 1: a real change of what watch returns
    await tester.pump();
    expect(log, [1]);
    expect(seen, [(5, 1)]);
  });
}
