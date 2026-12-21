// Testability: signals shop (lib/signals_shop.dart).
// fake_async comes in through flutter_test (transitive).
// --- setup
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/shared.dart';
import 'package:lucia_comparison/signals_shop.dart';
import 'package:signals_flutter/signals_flutter.dart';

class StubApi extends FakeApi {
  @override
  Future<List<Product>> search(String query) async {
    calls++;
    return const [Product('tea', 'Tea', 7)];
  }
}

const wait = Duration(milliseconds: 300);

void main() {
  // --- unit
  // computedAsync is lazy: something must read it for a fetch to start,
  // so each test subscribes with an effect.
  test('debounce: 3 queries make 1 request', () {
    fakeAsync((clock) {
      final api = FakeApi();
      final s = Shop(api);
      final stop = effect(() => s.results.value);
      for (final q in ['a', 'ap', 'app']) {
        s.search(q);
        clock.elapse(const Duration(milliseconds: 50));
      }
      clock.elapse(const Duration(milliseconds: 400));
      expect(api.calls, 1);
      expect(s.results.value.value!.length, 2);
      stop();
      s.dispose();
    });
  });

  test('latest answer wins', () {
    fakeAsync((clock) {
      final s = Shop(FakeApi());
      final stop = effect(() => s.results.value);
      s.search('slow');
      clock.elapse(const Duration(milliseconds: 350));
      s.search('pea');
      clock.elapse(const Duration(seconds: 1));
      expect(s.results.value.value!.map((p) => p.id), ['peach', 'pear']);
      stop();
      s.dispose();
    });
  });

  test('error then retry', () {
    fakeAsync((clock) {
      final api = FakeApi()..fail = true;
      final s = Shop(api);
      final stop = effect(() => s.results.value);
      s.search('plum');
      clock.elapse(const Duration(milliseconds: 500));
      expect(s.results.value, isA<AsyncError<List<Product>>>());
      api.fail = false;
      s.results.reload();
      clock.elapse(const Duration(milliseconds: 200));
      expect(s.results.value.value!.single.id, 'plum');
      stop();
      s.dispose();
    });
  });

  test('cart add + total', () {
    final s = Shop(FakeApi())
      ..cart.add(catalog[0])
      ..cart.add(catalog[2]);
    expect(s.cart.length, 2);
    expect(s.total.value, 40);
  });

  // --- widget
  testWidgets('widget: fake API through the constructor', (tester) async {
    await tester.pumpWidget(app(SignalsShop(StubApi())));
    await tester.enterText(find.byType(EditableText), 'x');
    await tester.pump(wait);
    await tester.pump();
    expect(find.text('Add tea'), findsOneWidget);
    await tester.tap(find.text('Add tea'));
    await tester.pump();
    expect(find.text('Total: 7'), findsOneWidget);
  });

  // --- seed
  // NOT POSSIBLE without refactoring: Shop is a field of the private
  // _SignalsShopState and SignalsShop takes no Shop. The only reachable
  // handle is ProductRow.shop, which exists only after a search shows
  // rows. This test gets the cart that way, so it is not a true seed.
  testWidgets('seeded cart (after a search, via ProductRow.shop)', (
    tester,
  ) async {
    await tester.pumpWidget(app(SignalsShop(FakeApi())));
    await tester.enterText(find.byType(EditableText), 'plum');
    await tester.pump(wait);
    await tester.pump(const Duration(milliseconds: 100));
    tester.widget<ProductRow>(find.byType(ProductRow)).shop.cart
      ..add(catalog[0])
      ..add(catalog[3]);
    await tester.pump();
    expect(find.text('Cart: 2'), findsOneWidget);
    expect(find.text('Total: 110'), findsOneWidget);
    expect(find.text('Add plum'), findsOneWidget);
  });
}
