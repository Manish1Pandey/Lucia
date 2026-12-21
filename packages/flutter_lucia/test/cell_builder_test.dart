// CellBuilder: a local cell with no StatefulWidget, kept across parent
// rebuilds and disposed with the widget.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _ltr(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

void main() {
  testWidgets('starts at initial and rebuilds on change', (tester) async {
    await tester.pumpWidget(
      _ltr(
        CellBuilder(
          0,
          (context, count) => GestureDetector(
            onTap: () => count.value++,
            child: Text('Tapped $count'),
          ),
        ),
      ),
    );
    expect(find.text('Tapped 0'), findsOneWidget);
    await tester.tap(find.text('Tapped 0'));
    await tester.pump();
    expect(find.text('Tapped 1'), findsOneWidget);
  });

  testWidgets('a parent rebuild keeps the value; a new initial is ignored', (
    tester,
  ) async {
    late Cell<int> seen;
    Widget build(int initial) => _ltr(
      CellBuilder(initial, (context, count) {
        seen = count;
        return Text('${count.value}');
      }),
    );
    await tester.pumpWidget(build(5));
    seen.value = 7;
    await tester.pump();
    final first = seen;
    await tester.pumpWidget(build(100));
    expect(find.text('7'), findsOneWidget);
    expect(identical(seen, first), isTrue);
  });

  testWidgets('also follows other stores read in the builder', (tester) async {
    final other = Cell('a');
    addTearDown(other.dispose);
    await tester.pumpWidget(
      _ltr(CellBuilder(1, (context, n) => Text('$n${other.state}'))),
    );
    expect(find.text('1a'), findsOneWidget);
    other.set('b');
    await tester.pump();
    expect(find.text('1b'), findsOneWidget);
  });

  testWidgets('disposes the cell when removed', (tester) async {
    late Cell<int> seen;
    await tester.pumpWidget(
      _ltr(
        CellBuilder(0, (context, count) {
          seen = count;
          return Text('${count.value}');
        }),
      ),
    );
    expect(seen.isDisposed, isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(seen.isDisposed, isTrue);
  });
}
