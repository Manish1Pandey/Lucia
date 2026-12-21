// Testability: Provider shop (lib/provider_shop.dart).
// fake_async comes in through flutter_test (transitive).
// --- setup
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/provider_shop.dart';
import 'package:lucia_comparison/shared.dart';
import 'package:provider/provider.dart';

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
      final m = SearchModel(api);
      for (final q in ['a', 'ap', 'app']) {
        m.search(q);
        clock.elapse(const Duration(milliseconds: 50));
      }
      clock.elapse(const Duration(milliseconds: 400));
      expect(api.calls, 1);
      expect(m.results.length, 2);
      m.dispose();
    });
  });

  test('latest answer wins', () {
    fakeAsync((clock) {
      final m = SearchModel(FakeApi());
      m.search('slow');
      clock.elapse(const Duration(milliseconds: 350));
      m.search('pea');
      clock.elapse(const Duration(seconds: 1));
      expect(m.results.map((p) => p.id), ['peach', 'pear']);
      m.dispose();
    });
  });

  test('error then retry', () {
    fakeAsync((clock) {
      final api = FakeApi()..fail = true;
      final m = SearchModel(api);
      m.search('plum');
      clock.elapse(const Duration(milliseconds: 500));
      expect(m.error, isNotNull);
      api.fail = false;
      m.retry();
      clock.elapse(const Duration(milliseconds: 200));
      expect(m.error, isNull);
      expect(m.results.single.id, 'plum');
      m.dispose();
    });
  });

  test('cart add + total', () {
    final cart = CartModel()
      ..add(catalog[0])
      ..add(catalog[2]);
    expect(cart.items.length, 2);
    expect(cart.total, 40);
  });

  // --- widget
  // ProviderShop creates its models inside build; a Provider override above
  // it is shadowed, so the fake goes in as the API.
  testWidgets('widget: fake API through the constructor', (tester) async {
    await tester.pumpWidget(app(ProviderShop(StubApi())));
    await tester.enterText(find.byType(EditableText), 'x');
    await tester.pump(wait);
    await tester.pump();
    expect(find.text('Add tea'), findsOneWidget);
    await tester.tap(find.text('Add tea'));
    await tester.pump();
    expect(find.text('Total: 7'), findsOneWidget);
  });

  // --- seed
  // ProviderShop's own MultiProvider creates CartModel() empty and shadows
  // any provider above it. Closest without refactoring: read the screen's
  // own model right after mounting and add to it.
  testWidgets('seeded cart (after mount, via context.read)', (tester) async {
    await tester.pumpWidget(app(ProviderShop(FakeApi())));
    tester.element(find.text('Cart: 0')).read<CartModel>()
      ..add(catalog[0])
      ..add(catalog[3]);
    await tester.pump();
    expect(find.text('Cart: 2'), findsOneWidget);
    expect(find.text('Total: 110'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'plum');
    await tester.pump(wait);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Add plum'), findsOneWidget);
  });
}
