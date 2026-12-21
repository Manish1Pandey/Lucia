// AsyncRefresh: pull-to-refresh that keeps the data on screen while it
// reloads, with no Watch and no keepData to write.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

Widget _list(List<String> items) =>
    ListView(children: [for (final s in items) Text(s)]);

Future<void> _pull(WidgetTester tester) async {
  await tester.fling(find.byType(Scrollable).first, const Offset(0, 300), 1000);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1)); // indicator settles
}

class _OrdersStore extends AsyncStore<List<String>> {
  int fetches = 0;
  Future<void> refresh() => load(() async => ['order ${++fetches}']);
}

void main() {
  testWidgets('first load spins; a pull keeps the list until new data', (
    tester,
  ) async {
    var next = Completer<List<String>>();
    final orders = AsyncCell<List<String>>();
    addTearDown(orders.dispose);
    unawaited(orders.load(() => next.future));

    await tester.pumpWidget(_app(AsyncRefresh(orders, data: _list)));
    expect(find.byType(RotationTransition), findsOneWidget); // spinner

    next.complete(['tea']);
    await tester.pump();
    expect(find.text('tea'), findsOneWidget);

    next = Completer<List<String>>();
    await _pull(tester);
    expect(orders.state.isRefreshing, isTrue);
    expect(find.text('tea'), findsOneWidget); // kept, not a spinner
    expect(find.bySemanticsLabel('Refreshing'), findsOneWidget);

    next.complete(['tea', 'cake']);
    await tester.pumpAndSettle();
    expect(find.text('cake'), findsOneWidget);
    expect(find.bySemanticsLabel('Refreshing'), findsNothing);
  });

  testWidgets('bouncing scroll physics (iOS) refreshes too', (tester) async {
    var calls = 0;
    final orders = AsyncCell<List<String>>();
    addTearDown(orders.dispose);
    unawaited(orders.load(() async => ['v${++calls}']));
    await tester.pumpWidget(_app(AsyncRefresh(orders, data: _list)));
    await tester.pump();
    expect(find.text('v1'), findsOneWidget);
    await _pull(tester);
    await tester.pumpAndSettle();
    expect(find.text('v2'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a short pull does not refresh', (tester) async {
    var calls = 0;
    final orders = AsyncCell<List<String>>();
    addTearDown(orders.dispose);
    unawaited(orders.load(() async => ['v${++calls}']));
    await tester.pumpWidget(_app(AsyncRefresh(orders, data: _list)));
    await tester.pump();
    await tester.drag(find.text('v1'), const Offset(0, 30));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.bySemanticsLabel('Pull to refresh'), findsNothing);
  });

  testWidgets('an error can be pulled again; default error text', (
    tester,
  ) async {
    var fail = true;
    final orders = AsyncCell<List<String>>();
    addTearDown(orders.dispose);
    unawaited(
      orders.load(() async => fail ? throw StateError('offline') : ['tea']),
    );

    await tester.pumpWidget(_app(AsyncRefresh(orders, data: _list)));
    await tester.pump();
    expect(find.textContaining('offline'), findsOneWidget);

    fail = false;
    await _pull(tester);
    await tester.pumpAndSettle();
    expect(find.text('tea'), findsOneWidget);
  });

  testWidgets('custom builders, empty, and onRefresh for any store', (
    tester,
  ) async {
    final store = _OrdersStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(
      _app(
        AsyncRefresh(
          store,
          onRefresh: store.refresh,
          loading: () => const Text('loading'),
          error: (e) => Text('failed: $e'),
          empty: () => const Text('no orders'),
          data: _list,
        ),
      ),
    );
    expect(find.text('loading'), findsOneWidget);

    store.set(const AsyncData([]));
    await tester.pump();
    expect(find.text('no orders'), findsOneWidget);

    await _pull(tester); // pull on the empty screen
    await tester.pumpAndSettle();
    expect(find.text('order 1'), findsOneWidget);
    expect(store.fetches, 1);
  });

  testWidgets('AsyncDerived reloads and QueryCell refetches by default', (
    tester,
  ) async {
    var derivedCalls = 0;
    final id = Cell(1);
    addTearDown(id.dispose);
    final derived = AsyncDerived<int, List<String>>(
      () => id.state,
      (i) async => ['d$i-${++derivedCalls}'],
    );
    addTearDown(derived.dispose);

    var queryCalls = 0;
    final query = CachedQuery<int, List<String>>(
      (i) async => ['q$i-${++queryCalls}'],
      staleAfter: null,
    );
    addTearDown(query.dispose);

    await tester.pumpWidget(
      _app(
        Row(
          children: [
            Expanded(child: AsyncRefresh(derived, data: _list)),
            Expanded(child: AsyncRefresh(query[1], data: _list)),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('d1-1'), findsOneWidget);
    expect(find.text('q1-1'), findsOneWidget);

    await tester.fling(find.text('d1-1'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();
    expect(find.text('d1-2'), findsOneWidget);

    await tester.fling(find.text('q1-1'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();
    expect(find.text('q1-2'), findsOneWidget);
  });

  test('asks for onRefresh when it cannot reload the store itself', () {
    final store = _OrdersStore();
    addTearDown(store.dispose);
    expect(
      () => AsyncRefresh(store, data: _list),
      throwsA(isA<AssertionError>()),
    );
  });
}
