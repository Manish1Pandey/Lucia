// FIXED 2026-12-19 (core: Derived notifications deferred while a computation runs; F1: first listener
// not called for the catch-up recompute). This file now guards the fix: it must keep passing.
// Finding F2 seen from a widget: the F2 graph (c -> a, b reads c then a, d reads a and b) shown by
// Watch widgets. A tap changes c; the reentrant read error is reported while notifying.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('fixed F2: Watch over the diamond, change c, no error, right text', (tester) async {
    final c = Cell<int>(0);
    final a = Derived<int>(() => c.state * 2);
    final b = Derived<int>(() => c.state + a.state);
    final d = Derived<int>(() => a.state + b.state);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Column(children: [
        Watch((_) => Text('b=${b.state}')), // subscribes b first: c's observers b, then a
        Watch((_) => Text('d=${d.state}')),
      ]),
    ));
    c.set(1);
    await tester.pump();
    expect(find.text('b=3'), findsOneWidget);
    expect(find.text('d=5'), findsOneWidget);
  });
}
