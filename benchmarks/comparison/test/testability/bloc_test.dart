// Testability: BLoC shop (lib/bloc_shop.dart).
// bloc_test and mocktail are not dev dependencies here, so plain
// flutter_test is used. fake_async comes in through flutter_test.
// --- setup
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/bloc_shop.dart';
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
  test('debounce: 3 queries make 1 request', () {
    fakeAsync((clock) {
      final api = FakeApi();
      final bloc = SearchBloc(api);
      for (final q in ['a', 'ap', 'app']) {
        bloc.add(QueryChanged(q));
        clock.elapse(const Duration(milliseconds: 50));
      }
      clock.elapse(const Duration(milliseconds: 400));
      expect(api.calls, 1);
      expect((bloc.state as SearchSuccess).products.length, 2);
      bloc.close();
      clock.flushMicrotasks();
    });
  });

  test('latest answer wins', () {
    fakeAsync((clock) {
      final bloc = SearchBloc(FakeApi());
      bloc.add(QueryChanged('slow'));
      clock.elapse(const Duration(milliseconds: 350));
      bloc.add(QueryChanged('pea'));
      clock.elapse(const Duration(seconds: 1));
      expect((bloc.state as SearchSuccess).products.map((p) => p.id), [
        'peach',
        'pear',
      ]);
      bloc.close();
      clock.flushMicrotasks();
    });
  });

  test('error then retry', () {
    fakeAsync((clock) {
      final api = FakeApi()..fail = true;
      final bloc = SearchBloc(api);
      bloc.add(QueryChanged('plum'));
      clock.elapse(const Duration(milliseconds: 500));
      expect(bloc.state, isA<SearchFailure>());
      api.fail = false;
      bloc.add(RetryRequested());
      clock.elapse(const Duration(milliseconds: 200));
      expect((bloc.state as SearchSuccess).products.single.id, 'plum');
      bloc.close();
      clock.flushMicrotasks();
    });
  });

  test('cart add + total', () {
    final cart = CartCubit()
      ..add(catalog[0])
      ..add(catalog[2]);
    expect(cart.state.length, 2);
    expect(cart.state.fold(0, (sum, p) => sum + p.price), 40);
    cart.close();
  });

  // --- widget
  // BlocShop creates its blocs inside build, so a mock bloc cannot be
  // handed in with BlocProvider.value; the fake goes in as the API.
  testWidgets('widget: fake API through the constructor', (tester) async {
    await tester.pumpWidget(app(BlocShop(StubApi())));
    await tester.enterText(find.byType(EditableText), 'x');
    await tester.pump(wait);
    await tester.pump();
    expect(find.text('Add tea'), findsOneWidget);
    await tester.tap(find.text('Add tea'));
    await tester.pump();
    expect(find.text('Total: 7'), findsOneWidget);
  });

  // --- seed
  // BlocShop's own MultiBlocProvider creates CartCubit() empty and shadows
  // any BlocProvider above it. Closest without refactoring: read the
  // screen's own cubit right after mounting and add to it.
  testWidgets('seeded cart (after mount, via context.read)', (tester) async {
    await tester.pumpWidget(app(BlocShop(FakeApi())));
    tester.element(find.text('Cart: 0')).read<CartCubit>()
      ..add(catalog[0])
      ..add(catalog[3]);
    await tester.pump(); // stream delivery is async: one pump to deliver,
    await tester.pump(); // one to rebuild
    expect(find.text('Cart: 2'), findsOneWidget);
    expect(find.text('Total: 110'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'plum');
    await tester.pump(wait);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Add plum'), findsOneWidget);
  });
}
