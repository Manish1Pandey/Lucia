// v0.4 widgets: FR-38 (`'$cell'` in a Watch), FR-39 (plain controllers,
// Watch without Scope), FR-42 (onReady).
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

Widget ltr(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

/// A controller with no base class (FR-39).
class Counter {
  final count = 0.cell;
  void increment() => count.value++;
}

class Closing implements Disposable {
  static int disposed = 0;
  final name = 'ana'.cell;
  @override
  void dispose() => disposed++;
}

class Ready extends Store<String> {
  Ready() : super('new');
  static final calls = <String>[];
  @override
  void onReady() {
    calls.add(
      'ready, mounted: ${find.text('ready-screen').evaluate().isNotEmpty}',
    );
    set('ready');
  }
}

class Item extends Store<int> {
  Item(int id) : super(id);
  static int ready = 0;
  @override
  void onReady() => ready++;
}

final _global = 0.cell;

void main() {
  scopeWatchTests();

  testWidgets('FR-39 a plain class with cells works with Scope', (
    tester,
  ) async {
    await tester.pumpWidget(
      ltr(
        Scope(
          create: [Counter.new],
          child: Watch(
            (context) => GestureDetector(
              onTap: context.of<Counter>().increment,
              child: Text('Clicks: ${context.of<Counter>().count}'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Clicks: 0'), findsOneWidget);
    await tester.tap(find.text('Clicks: 0'));
    await tester.pump();
    expect(find.text('Clicks: 1'), findsOneWidget);
  });

  testWidgets('FR-39 Watch needs no Scope for a cell held anywhere', (
    tester,
  ) async {
    await tester.pumpWidget(ltr(Watch((_) => Text('$_global'))));
    expect(find.text('0'), findsOneWidget);
    _global.value++;
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('FR-39 Scope still disposes a plain Disposable', (tester) async {
    Closing.disposed = 0;
    await tester.pumpWidget(
      ltr(
        Scope(
          create: [Closing.new],
          child: Watch((context) => Text(context.of<Closing>().name.value)),
        ),
      ),
    );
    expect(find.text('ana'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(Closing.disposed, 1);
  });

  testWidgets('FR-42 onReady runs once, after the first frame', (tester) async {
    Ready.calls.clear();
    await tester.pumpWidget(
      ltr(
        Scope(
          create: [Ready.new],
          child: Watch(
            (context) => Column(
              children: [
                const Text('ready-screen'),
                Text(context.of<Ready>().state),
              ],
            ),
          ),
        ),
      ),
    );
    expect(Ready.calls, ['ready, mounted: true']);
    await tester.pump();
    expect(find.text('ready'), findsOneWidget);
    await tester.pump();
    await tester.pump();
    expect(Ready.calls, hasLength(1));
  });

  testWidgets('FR-42 onReady also for family members, once each', (
    tester,
  ) async {
    Item.ready = 0;
    final ids = [1, 2].cell;
    await tester.pumpWidget(
      ltr(
        Scope(
          create: [Item.new],
          child: Watch(
            (context) => Column(
              children: [
                for (final id in ids.value)
                  Text('${context.of<Item>(id).state}'),
              ],
            ),
          ),
        ),
      ),
    );
    expect(Item.ready, 2);
    ids.value = [1, 2, 3];
    await tester.pump();
    await tester.pump();
    expect(Item.ready, 3);
  });

  testWidgets('FR-42 a store disposed before the frame never gets onReady', (
    tester,
  ) async {
    Ready.calls.clear();
    await tester.pumpWidget(
      ltr(
        Scope(
          create: [Ready.new],
          child: Builder(
            builder: (context) {
              context.of<Ready>().dispose();
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(Ready.calls, isEmpty);
  });
}

class Child extends StatelessWidget {
  const Child({super.key});
  @override
  Widget build(BuildContext context) =>
      Watch((context) => Text('child ${context.of<Closing>().name}'));
}

void scopeWatchTests() {
  testWidgets('FR-44 Scope.watch builds, rebuilds, provides and disposes', (
    tester,
  ) async {
    Closing.disposed = 0;
    late Closing made;
    await tester.pumpWidget(
      ltr(
        Scope.watch(Closing.new, (c) {
          made = c;
          return Column(children: [Text('top ${c.name}'), const Child()]);
        }),
      ),
    );
    expect(find.text('top ana'), findsOneWidget);
    expect(find.text('child ana'), findsOneWidget);
    made.name.value = 'bo';
    await tester.pump();
    expect(find.text('top bo'), findsOneWidget);
    expect(find.text('child bo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(Closing.disposed, 1);
  });
}
