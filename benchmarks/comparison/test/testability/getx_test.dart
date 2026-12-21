// Testability: GetX shop (lib/getx_shop.dart).
// fake_async comes in through flutter_test (transitive).
// --- setup
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lucia_comparison/getx_shop.dart';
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
  tearDown(Get.reset); // GetX keeps controllers in a global registry
  // --- unit
  // onInit (which starts the debounce worker) runs only through Get.put.
  test('debounce: 3 queries make 1 request', () {
    fakeAsync((clock) {
      final api = FakeApi();
      final c = Get.put(ShopController(api));
      for (final q in ['a', 'ap', 'app']) {
        c.query.value = q;
        clock.elapse(const Duration(milliseconds: 50));
      }
      clock.elapse(const Duration(milliseconds: 400));
      expect(api.calls, 1);
      expect(c.results.length, 2);
    });
  });

  test('latest answer wins', () {
    fakeAsync((clock) {
      final c = Get.put(ShopController(FakeApi()));
      c.query.value = 'slow';
      clock.elapse(const Duration(milliseconds: 350));
      c.query.value = 'pea';
      clock.elapse(const Duration(seconds: 1));
      expect(c.results.map((p) => p.id), ['peach', 'pear']);
    });
  });

  test('error then retry', () {
    fakeAsync((clock) {
      final api = FakeApi()..fail = true;
      final c = Get.put(ShopController(api));
      c.query.value = 'plum';
      clock.elapse(const Duration(milliseconds: 500));
      expect(c.error.value, isNotNull);
      api.fail = false;
      c.fetch();
      clock.elapse(const Duration(milliseconds: 200));
      expect(c.error.value, isNull);
      expect(c.results.single.id, 'plum');
    });
  });

  test('cart add + total', () {
    final c = ShopController(FakeApi())
      ..cart.add(catalog[0])
      ..cart.add(catalog[2]);
    expect(c.cart.length, 2);
    expect(c.total, 40);
  });

  // --- widget
  testWidgets('widget: fake API through the constructor', (tester) async {
    await tester.pumpWidget(app(GetxShop(StubApi())));
    await tester.enterText(find.byType(EditableText), 'x');
    await tester.pump(wait);
    await tester.pump();
    expect(find.text('Add tea'), findsOneWidget);
    await tester.tap(find.text('Add tea'));
    await tester.pump();
    expect(find.text('Total: 7'), findsOneWidget);
  });

  // --- seed
  // Get.put keeps an instance that is already registered, so a controller
  // put before pumping wins over the one GetxShop builds (whose api is then
  // ignored: a silent trap).
  testWidgets('seeded cart (Get.put before pump)', (tester) async {
    final api = FakeApi();
    Get.put(ShopController(api)..cart.addAll([catalog[0], catalog[3]]));
    await tester.pumpWidget(app(GetxShop(api)));
    expect(find.text('Cart: 2'), findsOneWidget);
    expect(find.text('Total: 110'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'plum');
    await tester.pump(wait);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Add plum'), findsOneWidget);
  });
}
