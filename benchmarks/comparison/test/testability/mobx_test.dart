// Testability: MobX shop (lib/mobx_shop.dart).
// fake_async comes in through flutter_test (transitive).
// --- setup
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/mobx_shop.dart';
import 'package:lucia_comparison/shared.dart';
import 'package:mobx/mobx.dart';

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
  test('debounce: 3 queries make 1 request', () {
    fakeAsync((clock) {
      final api = FakeApi();
      final s = SearchStore(api);
      for (final q in ['a', 'ap', 'app']) {
        s.search(q);
        clock.elapse(const Duration(milliseconds: 50));
      }
      clock.elapse(const Duration(milliseconds: 400));
      expect(api.calls, 1);
      expect(s.results.value!.length, 2);
      s.dispose();
    });
  });

  test('latest answer wins', () {
    fakeAsync((clock) {
      final s = SearchStore(FakeApi());
      s.search('slow');
      clock.elapse(const Duration(milliseconds: 350));
      s.search('pea');
      clock.elapse(const Duration(seconds: 1));
      expect(s.results.value!.map((p) => p.id), ['peach', 'pear']);
      s.dispose();
    });
  });

  test('error then retry', () {
    fakeAsync((clock) {
      final api = FakeApi()..fail = true;
      final s = SearchStore(api);
      s.search('plum');
      clock.elapse(const Duration(milliseconds: 500));
      expect(s.results.status, FutureStatus.rejected);
      api.fail = false;
      s.retry();
      clock.elapse(const Duration(milliseconds: 200));
      expect(s.results.value!.single.id, 'plum');
      s.dispose();
    });
  });

  test('cart add + total', () {
    final cart = CartStore()
      ..add(catalog[0])
      ..add(catalog[2]);
    expect(cart.items.length, 2);
    expect(cart.total, 40);
  });

  // --- widget
  testWidgets('widget: fake API through the constructor', (tester) async {
    await tester.pumpWidget(app(MobxShop(StubApi())));
    await tester.enterText(find.byType(EditableText), 'x');
    await tester.pump(wait);
    await tester.pump();
    expect(find.text('Add tea'), findsOneWidget);
    await tester.tap(find.text('Add tea'));
    await tester.pump();
    expect(find.text('Total: 7'), findsOneWidget);
  });

  // --- seed
  // NOT POSSIBLE without refactoring: the CartStore is a field of the
  // private _MobxShopState, there is no provider to look it up, and
  // MobxShop takes no cart. The only reachable handle is ProductRow.cart,
  // which exists only after a search shows rows. This test gets the cart
  // that way (a search first), so it is not a true seed.
  testWidgets('seeded cart (after a search, via ProductRow.cart)', (
    tester,
  ) async {
    await tester.pumpWidget(app(MobxShop(FakeApi())));
    await tester.enterText(find.byType(EditableText), 'plum');
    await tester.pump(wait);
    await tester.pump(const Duration(milliseconds: 100));
    tester.widget<ProductRow>(find.byType(ProductRow)).cart
      ..add(catalog[0])
      ..add(catalog[3]);
    await tester.pump();
    expect(find.text('Cart: 2'), findsOneWidget);
    expect(find.text('Total: 110'), findsOneWidget);
    expect(find.text('Add plum'), findsOneWidget);
  });
}
