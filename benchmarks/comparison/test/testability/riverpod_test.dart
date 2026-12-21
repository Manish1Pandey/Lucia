// Testability: Riverpod shop (lib/riverpod_shop.dart).
// fake_async comes in through flutter_test (transitive).
// --- setup
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/riverpod_shop.dart';
import 'package:lucia_comparison/shared.dart';

class StubApi extends FakeApi {
  @override
  Future<List<Product>> search(String query) async {
    calls++;
    return const [Product('tea', 'Tea', 7)];
  }
}

class SeededCart extends CartNotifier {
  @override
  List<Product> build() => [catalog[0], catalog[3]];
}

const wait = Duration(milliseconds: 300);

ProviderContainer shop(FakeApi api) {
  final c = ProviderContainer.test(
    overrides: [apiProvider.overrideWithValue(api)],
    retry: (_, _) => null,
  );
  c.listen(resultsProvider, (_, _) {}); // keep the autoDispose alive
  return c;
}

void main() {
  // --- unit
  test('debounce: 3 queries make 1 request', () {
    fakeAsync((clock) {
      final api = FakeApi();
      final c = shop(api);
      for (final q in ['a', 'ap', 'app']) {
        c.read(queryProvider.notifier).set(q);
        clock.elapse(const Duration(milliseconds: 50));
      }
      clock.elapse(const Duration(milliseconds: 400));
      expect(api.calls, 1);
      expect(c.read(resultsProvider).value!.length, 2);
    });
  });

  test('latest answer wins', () {
    fakeAsync((clock) {
      final c = shop(FakeApi());
      c.read(queryProvider.notifier).set('slow');
      clock.elapse(const Duration(milliseconds: 350));
      c.read(queryProvider.notifier).set('pea');
      clock.elapse(const Duration(seconds: 1));
      expect(c.read(resultsProvider).value!.map((p) => p.id), [
        'peach',
        'pear',
      ]);
    });
  });

  test('error then retry', () {
    fakeAsync((clock) {
      final api = FakeApi()..fail = true;
      final c = shop(api);
      c.read(queryProvider.notifier).set('plum');
      clock.elapse(const Duration(milliseconds: 500));
      expect(c.read(resultsProvider).hasError, isTrue);
      api.fail = false;
      c.invalidate(resultsProvider);
      clock.elapse(const Duration(milliseconds: 500));
      expect(c.read(resultsProvider).value!.single.id, 'plum');
    });
  });

  test('cart add + total', () {
    final c = ProviderContainer.test();
    c.read(cartProvider.notifier)
      ..add(catalog[0])
      ..add(catalog[2]);
    expect(c.read(cartProvider).length, 2);
    expect(c.read(totalProvider), 40);
  });

  // --- widget
  testWidgets('widget: fake API through the constructor', (tester) async {
    await tester.pumpWidget(app(RiverpodShop(StubApi())));
    await tester.enterText(find.byType(EditableText), 'x');
    await tester.pump(wait);
    await tester.pump();
    expect(find.text('Add tea'), findsOneWidget);
    await tester.tap(find.text('Add tea'));
    await tester.pump();
    expect(find.text('Total: 7'), findsOneWidget);
  });

  // --- seed
  // RiverpodShop has its own ProviderScope; an outer ProviderScope with an
  // override still reaches the cart because cartProvider is not scoped.
  // Gotcha found: once nested, resultsProvider lives in the OUTER container
  // and no longer sees the inner apiProvider override (search shows
  // UnimplementedError), so the API must be overridden out here too.
  testWidgets('seeded cart (outer ProviderScope override)', (tester) async {
    final api = FakeApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartProvider.overrideWith(SeededCart.new),
          apiProvider.overrideWithValue(api),
        ],
        child: app(RiverpodShop(api)),
      ),
    );
    expect(find.text('Cart: 2'), findsOneWidget);
    expect(find.text('Total: 110'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'plum');
    await tester.pump(wait);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Add plum'), findsOneWidget);
  });
}
