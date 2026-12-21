// The Watch rebuild path: marks its element dirty directly, defers only
// while a build is running, and looks stores up from the scope cache.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

void main() {
  testWidgets('several changes between two frames rebuild once', (
    tester,
  ) async {
    final count = Cell(0);
    var builds = 0;
    await tester.pumpWidget(
      _app(
        Watch((_) {
          builds++;
          return Text('${count.state}');
        }),
      ),
    );
    count
      ..set(1)
      ..set(2)
      ..set(3);
    await tester.pump();
    expect(builds, 2);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('a Watch removed while its deferred rebuild is pending does '
      'not throw', (tester) async {
    final count = Cell(0);
    final show = Cell(true);
    await tester.pumpWidget(
      _app(
        Watch(
          (_) => Column(
            children: [
              if (show.state) Watch((_) => Text('a=${count.state}')),
              Watch((_) {
                // Changes `count` mid-build and hides its watcher.
                if (show.state && count.peek == 0) {
                  count.set(1);
                }
                return const SizedBox();
              }),
            ],
          ),
        ),
      ),
    );
    show.set(false);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('a='), findsNothing);
  });

  testWidgets('a new builder from the parent is used on the next build', (
    tester,
  ) async {
    final count = Cell(0);
    Widget app(String label) =>
        _app(Watch((_) => Text('$label ${count.state}')));
    await tester.pumpWidget(app('x'));
    await tester.pumpWidget(app('y'));
    expect(find.text('y 0'), findsOneWidget);
    count.set(1);
    await tester.pump();
    expect(find.text('y 1'), findsOneWidget);
  });

  testWidgets('context.of finds the same store on every rebuild', (
    tester,
  ) async {
    final seen = <Cell<int>>{};
    late Cell<int> created;
    await tester.pumpWidget(
      _app(
        Scope(
          create: [() => created = Cell(0)],
          child: Watch((context) {
            final cell = context.of<Cell<int>>();
            seen.add(cell);
            return Text('${cell.state}');
          }),
        ),
      ),
    );
    for (var i = 1; i <= 3; i++) {
      created.set(i);
      await tester.pump();
    }
    expect(seen, hasLength(1));
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('context.of for a type the scope lacks still throws, every '
      'time', (tester) async {
    late BuildContext inner;
    await tester.pumpWidget(
      _app(
        Scope(
          create: [() => Cell(0)],
          child: Builder(
            builder: (context) {
              inner = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(() => inner.of<ListCell<int>>(), throwsFlutterError);
    expect(() => inner.of<ListCell<int>>(), throwsFlutterError);
    expect(inner.of<Cell<int>>().peek, 0);
  });

  testWidgets('one change rebuilds exactly the watchers of that store, once, '
      'for any number of rebuilds', (tester) async {
    final a = Cell(0);
    final b = Cell(0);
    var aBuilds = 0;
    var bBuilds = 0;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            Watch((_) {
              aBuilds++;
              return Text('a${a.state}');
            }),
            Watch((_) {
              bBuilds++;
              return Text('b${b.state}');
            }),
          ],
        ),
      ),
    );
    for (var i = 1; i <= 50; i++) {
      a.set(i);
      await tester.pump();
    }
    expect(aBuilds, 51);
    expect(bBuilds, 1);
    // The dependency stays subscribed exactly once across rebuilds: one more
    // change still yields exactly one more build.
    a.set(100);
    await tester.pump();
    expect(aBuilds, 52);
  });

  testWidgets('a select whose value did not change does not rebuild', (
    tester,
  ) async {
    final pair = Cell((1, 1));
    var builds = 0;
    await tester.pumpWidget(
      _app(
        Watch((_) {
          builds++;
          return Text('${pair.select((p) => p.$1)}');
        }),
      ),
    );
    for (var i = 0; i < 20; i++) {
      pair.set((1, i + 2));
      await tester.pump();
    }
    expect(builds, 1);
    pair.set((9, 0));
    await tester.pump();
    expect(builds, 2);
  });
}
