// Hot reload: Watch, React and Scope trigger one recompute of live Derived
// values per reassemble. `factor` stands in for code a hot reload changed.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

var factor = 2;
var computes = 0;
int scaled(int v) {
  computes++;
  return v * factor;
}

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

class Counter extends Store<int> {
  Counter() : super(1);
  late final doubled = Derived(() => scaled(state));
  void inc() => set(state + 1);
}

void main() {
  setUp(() {
    factor = 2;
    computes = 0;
  });

  testWidgets('a global Derived shows the new formula after reassemble', (
    tester,
  ) async {
    final c = Cell(3);
    final d = Derived(() => scaled(c.state));
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            Watch((_) => Text('a ${d.state}')),
            Watch((_) => Text('b ${d.state}')),
          ],
        ),
      ),
    );
    expect(find.text('a 6'), findsOneWidget);
    factor = 3;
    final before = computes;
    unawaited(tester.binding.reassembleApplication());
    await tester.pump();
    expect(find.text('a 9'), findsOneWidget);
    expect(find.text('b 9'), findsOneWidget);
    expect(computes - before, 1, reason: 'once per reload, not per Watch');
    c.set(4);
    await tester.pump();
    expect(find.text('a 12'), findsOneWidget);
  });

  testWidgets('a Derived inside a Scope-created store updates too', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Scope(
          create: [Counter.new],
          child: Watch((context) {
            final s = context.of<Counter>();
            return Text('${s.state} ${s.doubled.state}');
          }),
        ),
      ),
    );
    expect(find.text('1 2'), findsOneWidget);
    factor = 10;
    unawaited(tester.binding.reassembleApplication());
    await tester.pump();
    expect(find.text('1 10'), findsOneWidget, reason: 'store state kept');
  });

  testWidgets('state is kept and later reloads keep working', (tester) async {
    final c = Cell(5);
    final d = Derived(() => scaled(c.state));
    await tester.pumpWidget(_app(Watch((_) => Text('${c.state}:${d.state}'))));
    factor = 3;
    unawaited(tester.binding.reassembleApplication());
    await tester.pump();
    expect(find.text('5:15'), findsOneWidget);
    factor = 4;
    unawaited(tester.binding.reassembleApplication());
    await tester.pump();
    expect(find.text('5:20'), findsOneWidget);
  });
}
