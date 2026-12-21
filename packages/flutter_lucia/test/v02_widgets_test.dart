import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

import 'support.dart';

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

class Auth extends Store<String> {
  Auth() : super('ana');
}

class Cart extends Store<int> {
  Cart(this.auth) : super(0);
  final Auth auth;
}

class Product extends Store<String> {
  Product(String id) : super('product $id');
  int disposed = 0;
  @override
  void dispose() {
    disposed++;
    super.dispose();
  }
}

class Typing extends Store<List<String>> {
  Typing() : super(const []);
  int runs = 0;
  final List<Completer<void>> gates = [];

  Future<void> search(String q) =>
      debounced(search, const Duration(milliseconds: 300), () => _record(q));

  Future<void> slowSearch(String q) =>
      debounced(slowSearch, const Duration(milliseconds: 300), () async {
        runs++;
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        set([q]);
      });

  Future<void> tap(String v) =>
      throttled(tap, const Duration(milliseconds: 300), () => _record(v));

  void _record(String v) {
    runs++;
    set([...state, v]);
  }
}

void main() {
  group('FR-17 tear-off factories + Scope.read', () {
    testWidgets('tear-offs and Scope.read resolve by type', (tester) async {
      late Cart cart;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [() => Cart(Scope.read()), Auth.new],
            child: Builder(
              builder: (context) {
                cart = context.of<Cart>();
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(cart.auth.state, 'ana');
    });

    testWidgets('a two-parameter entry is rejected with guidance', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Scope(
            create: [(int a, int b) => Cart(Auth())],
            child: Builder(
              builder: (context) {
                context.of<Cart>();
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(tester.takeException().toString(), contains('take no parameters'));
    });

    test('Scope.read outside a factory explains itself', () {
      expect(
        () => Scope.read<Auth>(),
        throwsA(
          isA<FlutterError>().having(
            (e) => e.message,
            'message',
            contains('outside a Scope factory'),
          ),
        ),
      );
    });
  });

  group('FR-18 debounce / throttle', () {
    testWidgets('debounced: 5 quick calls run once, the last', (tester) async {
      final store = Typing();
      final calls = <Future<void>>[];
      for (final q in ['a', 'ab', 'abc', 'abcd', 'abcde']) {
        calls.add(store.search(q));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(store.runs, 0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(store.runs, 1);
      expect(store.state, ['abcde']);
      await Future.wait(calls); // superseded calls complete too
    });

    testWidgets('debounced: a newer run cancels a still-running one', (
      tester,
    ) async {
      final store = Typing();
      unawaited(store.slowSearch('old'));
      await tester.pump(const Duration(milliseconds: 300));
      unawaited(store.slowSearch('new'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(store.runs, 2);
      store.gates[1].complete();
      await tester.pump();
      store.gates[0].complete(); // stale result arrives last
      await tester.pump();
      expect(store.state, ['new']);
    });

    testWidgets('throttled: first runs, rest ignored for the window', (
      tester,
    ) async {
      final store = Typing();
      for (final v in ['a', 'b', 'c', 'd', 'e']) {
        await store.tap(v);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(store.state, ['a']);
      await tester.pump(const Duration(milliseconds: 300));
      await store.tap('f');
      expect(store.state, ['a', 'f']);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('dispose cancels pending timers', (tester) async {
      final store = Typing();
      final pending = store.search('x');
      unawaited(store.tap('y'));
      store.dispose();
      await pending; // completed by dispose, no time passes; a timer left
      // running here would fail the test ("A Timer is still pending").
      expect(store.runs, 1); // only the throttled call that ran at once
      await store.search('z');
      await store.tap('z');
      expect(store.runs, 1);
    });
  });

  group('FR-21 Scope.value', () {
    testWidgets('provides an existing store and never disposes it', (
      tester,
    ) async {
      final store = CounterStore();
      await tester.pumpWidget(
        _app(
          Scope.value(
            values: [store],
            child: Watch((c) => Text('${c.of<CounterStore>().state}')),
          ),
        ),
      );
      store.increment();
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      await tester.pumpWidget(_app(const SizedBox()));
      expect(store.isDisposed, isFalse);
      expect(store.disposed, 0);
    });
  });

  group('FR-22 family in a scope', () {
    testWidgets('one store per key, evict, disposed with the scope', (
      tester,
    ) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [Product.new],
            child: Builder(
              builder: (context) {
                ctx = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      final a = ctx.of<Product>('a');
      expect(a.state, 'product a');
      expect(identical(ctx.of<Product>('a'), a), isTrue);
      final b = ctx.of<Product>('b');
      expect(identical(a, b), isFalse);
      ctx.evict<Product>('a');
      expect(a.disposed, 1);
      expect(identical(ctx.of<Product>('a'), a), isFalse);
      ctx.evict<CounterStore>('none'); // nothing registered: no-op
      await tester.pumpWidget(_app(const SizedBox()));
      expect(b.disposed, 1);
    });

    testWidgets('reading a family without a key explains itself', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Scope(
            create: [Product.new],
            child: Builder(
              builder: (context) {
                context.of<Product>();
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(tester.takeException().toString(), contains('it is a family'));
    });

    testWidgets('reading a single store with a key explains itself', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Scope(
            create: [Auth.new],
            child: Builder(
              builder: (context) {
                context.of<Auth>('x');
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(tester.takeException().toString(), contains('without a key'));
    });
  });

  group('FR-25 pause hidden', () {
    testWidgets('no rebuilds while hidden, one catch-up when shown', (
      tester,
    ) async {
      final store = CounterStore();
      var builds = 0;
      final watch = Watch((_) {
        builds++;
        return Text('${store.state}');
      });
      final visible = ValueNotifier(true);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: visible,
            builder: (_, on, child) => TickerMode(enabled: on, child: child!),
            child: watch,
          ),
        ),
      );
      expect(builds, 1);
      visible.value = false;
      await tester.pump();
      store
        ..increment()
        ..increment()
        ..increment();
      await tester.pump();
      expect(builds, 1);
      visible.value = true;
      await tester.pump();
      await tester.pump();
      expect(builds, 2);
      expect(find.text('3', skipOffstage: false), findsOneWidget);

      // Hidden and shown again with no change: no rebuild.
      visible.value = false;
      await tester.pump();
      visible.value = true;
      await tester.pump();
      expect(builds, 2);
    });
  });

  group('FR-29 listenable', () {
    testWidgets('ValueListenableBuilder follows the store', (tester) async {
      final store = CounterStore();
      expect(identical(store.listenable, store.listenable), isTrue);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<int>(
            valueListenable: store.listenable,
            builder: (_, v, _) => Text('$v'),
          ),
        ),
      );
      store.increment();
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      await tester.pumpWidget(_app(const SizedBox()));
    });
  });
}
