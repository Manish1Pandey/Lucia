// Opt-in lean cells and ItemsCell on a device: a LeanIntCell counter and an
// ItemsCell list, each read by its own Watch. Taps and list changes rebuild
// only the Watch that read what changed, and a change that changes nothing
// rebuilds nothing.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _Counts {
  int counter = 0;
  int items = 0;
  int both = 0;
}

Widget _app(LeanIntCell count, ItemsCell<String> items, _Counts builds) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Watch((_) {
          builds.counter++;
          return Text('count ${count.value}', key: const ValueKey('count'));
        }),
        GestureDetector(
          key: const ValueKey('inc'),
          onTap: () => count.value++,
          child: const SizedBox(width: 160, height: 60, child: Text('increment')),
        ),
        GestureDetector(
          key: const ValueKey('add'),
          onTap: () => items.add('item ${items.peek.length}'),
          child: const SizedBox(width: 160, height: 60, child: Text('add item')),
        ),
        Watch((_) {
          builds.items++;
          return Text('items ${items.length}: ${items.state.join(',')}', key: const ValueKey('items'));
        }),
        Watch((_) {
          builds.both++;
          return Text('sum ${count.value + items.length}', key: const ValueKey('sum'));
        }),
      ],
    ),
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('LeanIntCell + ItemsCell with Watch: taps, add/remove, rebuild counts', (t) async {
    final count = LeanIntCell(0);
    final items = ItemsCell<String>(['a']);
    final builds = _Counts();
    await t.pumpWidget(_app(count, items, builds));
    expect(find.text('count 0'), findsOneWidget);
    expect(find.text('items 1: a'), findsOneWidget);
    expect(find.text('sum 1'), findsOneWidget);
    expect((builds.counter, builds.items, builds.both), (1, 1, 1));

    // Tap the counter three times: the counter and sum Watches rebuild once
    // per tap, the list Watch does not.
    for (var i = 1; i <= 3; i++) {
      await t.tap(find.byKey(const ValueKey('inc')));
      await t.pump();
      expect(find.text('count $i'), findsOneWidget);
    }
    expect(find.text('sum 4'), findsOneWidget);
    expect((builds.counter, builds.items, builds.both), (4, 1, 4));

    // Same value: no notification, no rebuild.
    count.value = 3;
    await t.pump();
    expect((builds.counter, builds.items, builds.both), (4, 1, 4));

    // Add two items by tap: the list and sum Watches rebuild, the counter does not.
    await t.tap(find.byKey(const ValueKey('add')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('add')));
    await t.pump();
    expect(find.text('items 3: a,item 1,item 2'), findsOneWidget);
    expect(find.text('sum 6'), findsOneWidget);
    expect((builds.counter, builds.items, builds.both), (4, 3, 6));

    // Remove one, then remove something that is not there (no change).
    expect(items.remove('item 1'), isTrue);
    await t.pump();
    expect(find.text('items 2: a,item 2'), findsOneWidget);
    expect(items.remove('missing'), isFalse);
    await t.pump();
    expect((builds.counter, builds.items, builds.both), (4, 4, 7));

    // removeAt, insert and an element set are one change each; setting an
    // element to an equal value is none.
    items.removeAt(0);
    await t.pump();
    items.insert(0, 'z');
    await t.pump();
    items[1] = 'y';
    await t.pump();
    items[1] = 'y';
    await t.pump();
    expect(find.text('items 2: z,y'), findsOneWidget);
    expect((builds.counter, builds.items, builds.both), (4, 7, 10));

    // state is a read-only copy, kept until the next change.
    final s1 = items.state;
    expect(identical(s1, items.state), isTrue);
    expect(() => s1.add('x'), throwsUnsupportedError);
    items.add('w');
    await t.pump();
    expect(identical(s1, items.state), isFalse);
    expect(items.state, ['z', 'y', 'w']);
    expect((builds.counter, builds.items, builds.both), (4, 8, 11));

    // batch: a counter change and a list change rebuild each Watch once.
    batch(() {
      count.value = 10;
      items.clear();
    });
    await t.pump();
    expect(find.text('count 10'), findsOneWidget);
    expect(find.text('items 0: '), findsOneWidget);
    expect(find.text('sum 10'), findsOneWidget);
    expect((builds.counter, builds.items, builds.both), (5, 9, 12));

    // set with the same contents: no change.
    items.set(const []);
    await t.pump();
    expect((builds.counter, builds.items, builds.both), (5, 9, 12));

    // Unmounting the Watches removes their listeners; later changes are fine.
    await t.pumpWidget(const SizedBox());
    count.value = 11;
    items.add('after');
    await t.pump();
    expect((builds.counter, builds.items, builds.both), (5, 9, 12));
    expect(count.peek, 11);
    expect(items.length, 1);

    count.dispose();
    items.dispose();
    expect(count.isDisposed, isTrue);
    count.value = 99;
    expect(count.peek, 11, reason: 'a disposed lean cell ignores changes');
  });

  testWidgets('LeanIntCell alwaysNotify rebuilds on the same value', (t) async {
    final ticks = LeanIntCell(0, alwaysNotify: true);
    var builds = 0;
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Watch((_) {
        builds++;
        return Text('t ${ticks.value}');
      }),
    ));
    expect(builds, 1);
    ticks.value = 0;
    await t.pump();
    expect(builds, 2);
    ticks.value = 1;
    await t.pump();
    expect(find.text('t 1'), findsOneWidget);
    expect(builds, 3);
    await t.pumpWidget(const SizedBox());
    ticks.dispose();
  });
}
