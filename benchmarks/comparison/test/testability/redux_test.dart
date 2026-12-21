// Testability: Redux shop (lib/redux_shop.dart).
// fake_async comes in through flutter_test (transitive).
// --- setup
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_redux/flutter_redux.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/redux_shop.dart';
import 'package:lucia_comparison/shared.dart';
import 'package:redux/redux.dart';

class StubApi extends FakeApi {
  @override
  Future<List<Product>> search(String query) async {
    calls++;
    return const [Product('tea', 'Tea', 7)];
  }
}

const wait = Duration(milliseconds: 300);

// The screen wires reducer + middleware inside its State; tests rebuild
// the same store from the public pieces.
Store<ShopState> shop(FakeApi api) => Store<ShopState>(
  shopReducer,
  initialState: const ShopState(),
  middleware: [SearchMiddleware(api).call],
);

void main() {
  // --- unit
  test('debounce: 3 queries make 1 request', () {
    fakeAsync((clock) {
      final api = FakeApi();
      final store = shop(api);
      for (final q in ['a', 'ap', 'app']) {
        store.dispatch(QueryChanged(q));
        clock.elapse(const Duration(milliseconds: 50));
      }
      clock.elapse(const Duration(milliseconds: 400));
      expect(api.calls, 1);
      expect(store.state.results.length, 2);
    });
  });

  test('latest answer wins', () {
    fakeAsync((clock) {
      final store = shop(FakeApi());
      store.dispatch(QueryChanged('slow'));
      clock.elapse(const Duration(milliseconds: 350));
      store.dispatch(QueryChanged('pea'));
      clock.elapse(const Duration(seconds: 1));
      expect(store.state.results.map((p) => p.id), ['peach', 'pear']);
    });
  });

  test('error then retry', () {
    fakeAsync((clock) {
      final api = FakeApi()..fail = true;
      final store = shop(api);
      store.dispatch(QueryChanged('plum'));
      clock.elapse(const Duration(milliseconds: 500));
      expect(store.state.error, isNotNull);
      api.fail = false;
      store.dispatch(RetryPressed());
      clock.elapse(const Duration(milliseconds: 200));
      expect(store.state.error, isNull);
      expect(store.state.results.single.id, 'plum');
    });
  });

  test('cart add + total (pure reducer)', () {
    var s = const ShopState();
    s = shopReducer(s, ProductAdded(catalog[0]));
    s = shopReducer(s, ProductAdded(catalog[2]));
    expect(s.cart.length, 2);
    expect(s.cart.fold(0, (sum, p) => sum + p.price), 40);
  });

  // --- widget
  testWidgets('widget: fake API through the constructor', (tester) async {
    await tester.pumpWidget(app(ReduxShop(StubApi())));
    await tester.enterText(find.byType(EditableText), 'x');
    await tester.pump(wait);
    await tester.pump();
    expect(find.text('Add tea'), findsOneWidget);
    await tester.tap(find.text('Add tea'));
    await tester.pump();
    expect(find.text('Total: 7'), findsOneWidget);
  });

  // --- seed
  // ReduxShop builds its Store with initialState: const ShopState() in its
  // State, and its own StoreProvider shadows any outer one. Closest
  // without refactoring: dispatch into the screen's store after mounting.
  testWidgets('seeded cart (after mount, via StoreProvider.of)', (
    tester,
  ) async {
    await tester.pumpWidget(app(ReduxShop(FakeApi())));
    StoreProvider.of<ShopState>(tester.element(find.text('Cart: 0')))
      ..dispatch(ProductAdded(catalog[0]))
      ..dispatch(ProductAdded(catalog[3]));
    await tester.pump(); // onChange is an async stream: one pump to deliver,
    await tester.pump(); // one to rebuild
    expect(find.text('Cart: 2'), findsOneWidget);
    expect(find.text('Total: 110'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'plum');
    await tester.pump(wait);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Add plum'), findsOneWidget);
  });
}
