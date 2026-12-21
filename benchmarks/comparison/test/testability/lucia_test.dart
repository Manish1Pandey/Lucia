// Testability: Lucia shop (lib/lucia_shop.dart).
// The test helpers (timeTest, matchers, tester steps) come with
// flutter_lucia: package:flutter_lucia/testing.dart, no test package.
// --- setup
import 'package:flutter_lucia/testing.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/shared.dart';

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
  // The shop has no logic class: the debounce/load call lives in the
  // widget's onChanged. These tests repeat that one call on the same cells.
  timeTest('debounce: 3 queries make 1 request', (time) async {
    final api = FakeApi();
    final results = Results.data(const []);
    await time.each(['a', 'ap', 'app'], 50, (q) {
      results.loadDebounced(wait, () => api.search(q));
    });
    await time.ms(400);
    expect(api.calls, 1);
    expect(results, isAsyncData(hasLength(2))); // apple, pineapple
  });

  timeTest('latest answer wins', (time) async {
    final api = FakeApi();
    final results = Results.data(const []);
    unawaited(results.loadDebounced(wait, () => api.search('slow')));
    await time.ms(350);
    unawaited(results.loadDebounced(wait, () => api.search('pea')));
    await time.seconds(1);
    expect(results.state.data!.map((p) => p.id), ['peach', 'pear']);
  });

  timeTest('error then retry', (time) async {
    final api = FakeApi()..fail = true;
    final results = Results.data(const []);
    unawaited(results.loadDebounced(wait, () => api.search('plum')));
    await time.ms(500);
    expect(results, isAsyncError());
    api.fail = false;
    unawaited(results.reload());
    await time.ms(200);
    expect(results.state.data!.single.id, 'plum');
  });

  test('cart add + total', () {
    final cart = Cart()
      ..add(catalog[0])
      ..add(catalog[2]);
    expect(cart.length, 2);
    expect(cart.fold(0, (sum, p) => sum + p.price), 40);
  });

  // --- widget
  testWidgets('widget: fake API through the constructor', (tester) async {
    await tester.pumpWidget(app(LuciaShop(StubApi())));
    await tester.typeText('x', wait);
    tester.expectText('Add tea');
    await tester.tapText('Add tea');
    tester.expectText('Total: 7');
  });

  // --- seed
  // LuciaShop builds its own Scope(create: [.., Cart.new]). pumpWithStores
  // (Scope.override) makes that Scope use the given cart instead of calling
  // Cart.new, from the first frame; the screen is unchanged.
  testWidgets('seeded cart (pumpWithStores)', (tester) async {
    final cart = Cart([catalog[0], catalog[3]]);
    await tester.pumpWithStores(app(LuciaShop(FakeApi())), stores: [cart]);
    tester.expectTexts(['Cart: 2', 'Total: 110']);
    await tester.typeText('plum', wait + const Duration(milliseconds: 100));
    tester.expectText('Add plum');
  });
}
