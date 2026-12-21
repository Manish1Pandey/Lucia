// v0.8 adversarial widget tests: StoreRef families / auto-dispose with
// Scope (FR-74), collections and AsyncCell in Watch (FR-73, FR-77), strict
// actions from widgets (FR-75).
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class Product extends Store<String> {
  Product(String id) : super('app:$id');
  int readies = 0;
  @override
  void onReady() => readies++;
}

class ScopedProduct extends Product {
  ScopedProduct(String id) : super(id) {
    set('scope:$id');
  }
}

class Counter extends Store<int> {
  Counter() : super(0);
  void plus() => action('plus', () => set(state + 1));
  void plusUnnamed() => set(state + 1);
}

class Holder extends Store<int> {
  Holder(this.product, this.counter) : super(0);
  final Product product;
  final Counter counter;
}

final product = StoreRef.family(Product.new);
final autoProduct = StoreRef.family(Product.new, autoDispose: true);
final counter = StoreRef(Counter.new);
final autoCounter = StoreRef(Counter.new, autoDispose: true);

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

Widget _reader(void Function(BuildContext) read) => Builder(
  builder: (context) {
    read(context);
    return const SizedBox();
  },
);

void main() {
  tearDown(() {
    StoreRef.resetAll();
    Lucia.actionRule = ActionRule.optional;
  });

  group('StoreRef families with Scope', () {
    testWidgets('the Scope family wins for every key; outside it, app-wide', (
      tester,
    ) async {
      late Product inP1;
      late Product inP2;
      late Product outP1;
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Scope(
                create: [ScopedProduct.new],
                child: _reader((c) {
                  inP1 = product('p1').of(c);
                  inP2 = product('p2').of(c);
                }),
              ),
              _reader((c) => outP1 = product('p1').of(c)),
            ],
          ),
        ),
      );
      expect(inP1.state, 'scope:p1');
      expect(inP2.state, 'scope:p2');
      expect(outP1.state, 'app:p1');
      expect(outP1, same(product('p1').instance));
      expect(product.keys, ['p1'], reason: 'Scope members are not app-wide');
    });

    testWidgets('same key read twice in a Scope is one instance', (
      tester,
    ) async {
      final seen = <Product>[];
      await tester.pumpWidget(
        _app(
          Scope(
            create: [ScopedProduct.new],
            child: Column(
              children: [
                _reader((c) => seen.add(product('k').of(c))),
                _reader((c) => seen.add(c.of<Product>('k'))),
              ],
            ),
          ),
        ),
      );
      expect(seen, hasLength(2));
      expect(seen[0], same(seen[1]));
    });

    testWidgets('a nested Scope family shadows the outer one', (tester) async {
      late Product inner;
      late Product outer;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [Product.new],
            child: Column(
              children: [
                _reader((c) => outer = product('x').of(c)),
                Scope(
                  create: [ScopedProduct.new],
                  child: _reader((c) => inner = product('x').of(c)),
                ),
              ],
            ),
          ),
        ),
      );
      expect(outer.state, 'app:x');
      expect(outer, isNot(same(product('x').instance)));
      expect(inner.state, 'scope:x');
    });

    testWidgets('a plain StoreRef is not satisfied by a family registration', (
      tester,
    ) async {
      final plain = StoreRef(() => Product('plain'));
      late Product seen;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [ScopedProduct.new],
            child: _reader((c) => seen = plain.of(c)),
          ),
        ),
      );
      expect(seen, same(plain.instance));
    });

    testWidgets('read() inside a Scope factory sees that Scope\'s members', (
      tester,
    ) async {
      late Holder holder;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [
              ScopedProduct.new,
              Counter.new,
              () => Holder(product('h').read(), counter.read()),
            ],
            child: _reader((c) => holder = c.of<Holder>()),
          ),
        ),
      );
      expect(holder.product.state, 'scope:h');
      expect(counter.hasInstance, isFalse);
      expect(holder.counter, isNot(same(counter.instance)));
    });

    testWidgets('Scope members are disposed with the Scope; app-wide stays', (
      tester,
    ) async {
      late Product scoped;
      late Product app;
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Scope(
                create: [ScopedProduct.new],
                child: _reader((c) => scoped = product('d').of(c)),
              ),
              _reader((c) => app = product('d').of(c)),
            ],
          ),
        ),
      );
      await tester.pumpWidget(
        _app(Column(children: [_reader((c) => app = product('d').of(c))])),
      );
      expect(scoped.isDisposed, isTrue);
      expect(app.isDisposed, isFalse);
    });

    testWidgets('evict then of(context) gives a fresh Scope member', (
      tester,
    ) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        _app(
          Scope(create: [ScopedProduct.new], child: _reader((c) => ctx = c)),
        ),
      );
      final first = product('e').of(ctx);
      ctx.evict<Product>('e');
      expect(first.isDisposed, isTrue);
      final second = product('e').of(ctx);
      expect(second, isNot(same(first)));
      expect(second.isDisposed, isFalse);
    });

    testWidgets('onReady runs once for a Scope family member', (tester) async {
      late Product seen;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [ScopedProduct.new],
            child: _reader((c) => seen = product('r').of(c)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(seen.readies, 1);
    });

    testWidgets(
      'of(context) under Scope.linked to a dead Scope falls back to app-wide '
      '("never throws")',
      (tester) async {
        final link = ScopeLink();
        Object? error;
        Counter? seen;
        await tester.pumpWidget(
          _app(
            Scope.linked(
              link: link,
              child: _reader((c) {
                try {
                  seen = counter.of(c);
                } catch (e) {
                  error = e;
                }
              }),
            ),
          ),
        );
        expect(error, isNull);
        expect(seen, same(counter.instance));
      },
    );

    testWidgets('a Scope given `() => ref.instance` does not leave a disposed '
        'app-wide store behind', (tester) async {
      await tester.pumpWidget(
        _app(
          Scope(
            create: [() => counter.instance],
            child: _reader((c) => c.of<Counter>()),
          ),
        ),
      );
      await tester.pumpWidget(_app(const SizedBox()));
      expect(counter.read().isDisposed, isFalse);
    });
  });

  group('autoDispose with widgets', () {
    testWidgets('kept across many Watch rebuilds, disposed when the Watch '
        'leaves', (tester) async {
      late Counter seen;
      await tester.pumpWidget(
        _app(
          Watch((c) {
            seen = autoCounter.of(c);
            return Text('${seen.state}');
          }),
        ),
      );
      for (var i = 0; i < 5; i++) {
        seen.plus();
        await tester.pump();
      }
      expect(find.text('5'), findsOneWidget);
      expect(seen.isDisposed, isFalse);
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pump();
      expect(seen.isDisposed, isTrue);
      expect(autoCounter.hasInstance, isFalse);
    });

    testWidgets('a Watch moved in the tree (GlobalKey) keeps the instance', (
      tester,
    ) async {
      final key = GlobalKey();
      late Counter seen;
      Widget watch() => Watch(key: key, (c) {
        seen = autoCounter.of(c);
        return Text('${seen.state}');
      });
      await tester.pumpWidget(_app(Column(children: [watch()])));
      final first = seen;
      await tester.pumpWidget(
        _app(Column(children: [SizedBox(child: watch())])),
      );
      await tester.pump();
      expect(first.isDisposed, isFalse);
      expect(seen, same(first));
    });

    testWidgets('autoDispose family: one member per key, each released with '
        'its Watch', (tester) async {
      final seen = <String, Product>{};
      Widget watchFor(String id) => Watch(key: ValueKey(id), (c) {
        final p = seen[id] = autoProduct(id).of(c);
        return Text(p.state);
      });
      await tester.pumpWidget(
        _app(Column(children: [watchFor('a'), watchFor('b')])),
      );
      expect(autoProduct.keys, unorderedEquals(['a', 'b']));
      await tester.pumpWidget(_app(Column(children: [watchFor('a')])));
      await tester.pump();
      expect(seen['b']!.isDisposed, isTrue);
      expect(seen['a']!.isDisposed, isFalse);
      expect(autoProduct.keys, ['a']);
    });

    testWidgets('a Watch that stops reading lets it go; reading again makes '
        'a new one', (tester) async {
      final show = Cell(true);
      final seen = <Counter>[];
      await tester.pumpWidget(
        _app(
          Watch((c) {
            if (!show.state) return const Text('off');
            final s = autoCounter.of(c);
            if (seen.isEmpty || !identical(seen.last, s)) seen.add(s);
            return Text('${s.state}');
          }),
        ),
      );
      show.set(false);
      await tester.pump();
      await tester.pump();
      expect(seen.single.isDisposed, isTrue);
      show.set(true);
      await tester.pump();
      expect(seen, hasLength(2));
      expect(seen.last.isDisposed, isFalse);
    });
  });

  group('collections and AsyncCell in Watch', () {
    testWidgets('ListCell: one rebuild per change, none for a no-op', (
      tester,
    ) async {
      final items = ListCell<int>();
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Watch((_) {
            builds++;
            return Text('${items.length}:${items.join(',')}');
          }),
        ),
      );
      items.add(1);
      await tester.pump();
      items
        ..remove(42)
        ..removeWhere((e) => e > 5);
      await tester.pump();
      items.addAll([3, 2]);
      items.sort();
      await tester.pump();
      expect(find.text('3:1,2,3'), findsOneWidget);
      expect(builds, 3);
    });

    testWidgets('MapCell and SetCell rebuild a Watch reading one key', (
      tester,
    ) async {
      final stock = MapCell<String, int>();
      final picked = SetCell<String>();
      await tester.pumpWidget(
        _app(
          Watch(
            (_) => Text('${stock['apple'] ?? 0} ${picked.contains('apple')}'),
          ),
        ),
      );
      stock['apple'] = 3;
      picked.add('apple');
      await tester.pump();
      expect(find.text('3 true'), findsOneWidget);
      stock.update('apple', (n) => n - 1);
      await tester.pump();
      expect(find.text('2 true'), findsOneWidget);
    });

    testWidgets('ListCell disposed by a Scope: later changes are ignored, '
        'no rebuild error', (tester) async {
      late ListCell<int> list;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [ListCell<int>.new],
            child: Watch((c) {
              list = c.of<ListCell<int>>();
              return Text('${list.length}');
            }),
          ),
        ),
      );
      list.add(1);
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      await tester.pumpWidget(_app(const SizedBox()));
      expect(list.isDisposed, isTrue);
      list.add(2);
      await tester.pump();
      expect(list, [1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AsyncCell from a Scope: newest load wins in the UI', (
      tester,
    ) async {
      late AsyncCell<String> cell;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [AsyncCell<String>.new],
            child: Watch((c) {
              cell = c.of<AsyncCell<String>>();
              return Text(
                cell.state.when(
                  loading: () => 'loading',
                  error: (e) => 'error',
                  data: (v) => v,
                ),
              );
            }),
          ),
        ),
      );
      final slow = Completer<String>();
      unawaited(cell.load(() => slow.future));
      unawaited(cell.load(() async => 'fast'));
      await tester.pump();
      await tester.pump();
      expect(find.text('fast'), findsOneWidget);
      slow.complete('slow');
      await tester.pump();
      expect(find.text('fast'), findsOneWidget);
    });

    testWidgets('AsyncCell disposed with its Scope during a load: no error', (
      tester,
    ) async {
      late AsyncCell<int> cell;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [AsyncCell<int>.new],
            child: _reader((c) => cell = c.of<AsyncCell<int>>()),
          ),
        ),
      );
      final c = Completer<int>();
      final f = cell.load(() => c.future);
      await tester.pumpWidget(_app(const SizedBox()));
      c.completeError(StateError('late'));
      await f;
      await tester.pump();
      expect(cell.isDisposed, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('strict actions from widgets', () {
    testWidgets('required: a button calling an unnamed change throws; a '
        'named one works; Watch reads never count', (tester) async {
      Lucia.actionRule = ActionRule.required;
      late Counter seen;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [Counter.new],
            child: Watch((c) {
              seen = c.of<Counter>();
              return Text('${seen.state}');
            }),
          ),
        ),
      );
      seen.plus();
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      expect(seen.plusUnnamed, throwsStateError);
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
    });
  });
}
