// Lean cells in widgets: Watch, React, select, listenable, Scope disposal.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia/src/core.dart' show debugListenerCount;

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

void main() {
  testWidgets('Watch rebuilds when a lean cell changes, once per frame', (
    tester,
  ) async {
    final count = LeanIntCell(0);
    final label = LeanStringCell('n');
    var builds = 0;
    await tester.pumpWidget(
      _app(
        Watch((_) {
          builds++;
          return Text('${label.value}=${count.value}');
        }),
      ),
    );
    expect(find.text('n=0'), findsOneWidget);
    count
      ..value = 1
      ..value = 2;
    label.value = 'm';
    await tester.pump();
    expect(builds, 2);
    expect(find.text('m=2'), findsOneWidget);
    count.value = 2; // same value: no rebuild
    await tester.pump();
    expect(builds, 2);
  });

  testWidgets('Watch with select rebuilds only when the slice changes', (
    tester,
  ) async {
    final count = LeanIntCell(1);
    var builds = 0;
    await tester.pumpWidget(
      _app(
        Watch((_) {
          builds++;
          return Text(count.select((v) => v.isEven) ? 'even' : 'odd');
        }),
      ),
    );
    count.value = 3;
    await tester.pump();
    expect(builds, 1);
    count.value = 4;
    await tester.pump();
    expect(builds, 2);
    expect(find.text('even'), findsOneWidget);
  });

  testWidgets('a removed Watch stops following; plain listeners stay', (
    tester,
  ) async {
    final on = LeanBoolCell(false);
    var plain = 0;
    on.addListener(() => plain++);
    await tester.pumpWidget(
      _app(Watch((_) => Text(on.value ? 'on' : 'off'))),
    );
    on.toggle();
    await tester.pump();
    expect(find.text('on'), findsOneWidget);
    await tester.pumpWidget(_app(const SizedBox()));
    expect(debugListenerCount(on), 1);
    on.toggle();
    expect(plain, 2);
  });

  testWidgets('React runs its side effect on a lean cell change', (
    tester,
  ) async {
    final count = LeanIntCell(0);
    final seen = <int>[];
    await tester.pumpWidget(
      _app(
        React<int>(
          watch: (_) => count.value,
          then: (_, v) => seen.add(v),
          child: const SizedBox(),
        ),
      ),
    );
    count.value = 5;
    await tester.pump();
    expect(seen, [5]);
  });

  testWidgets('listenable works with ValueListenableBuilder', (tester) async {
    final ratio = LeanDoubleCell(0.5);
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder<double>(
          valueListenable: ratio.listenable,
          builder: (_, v, _) => Text('$v'),
        ),
      ),
    );
    ratio.value = 0.75;
    await tester.pump();
    expect(find.text('0.75'), findsOneWidget);
  });

  testWidgets('a Scope disposes the lean cells it created', (tester) async {
    late LeanIntCell cell;
    await tester.pumpWidget(
      _app(
        Scope(
          create: [() => cell = LeanIntCell(1)],
          child: Builder(
            builder: (context) =>
                Watch((context) => Text('${context.of<LeanIntCell>().value}')),
          ),
        ),
      ),
    );
    expect(find.text('1'), findsOneWidget);
    cell.value = 2;
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    await tester.pumpWidget(_app(const SizedBox()));
    expect(cell.isDisposed, isTrue);
  });
}
