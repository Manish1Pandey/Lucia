import 'package:async_redux/async_redux.dart';
import 'package:flutter/widgets.dart';

import '../shared.dart';

class AppState {
  const AppState({
    this.query = '',
    this.results = const [],
    this.cart = const [],
  });
  final String query;
  final List<Product> results;
  final List<Product> cart;
  int get total => cart.fold(0, (sum, p) => sum + p.price);

  AppState copy({String? query, List<Product>? results, List<Product>? cart}) =>
      AppState(
        query: query ?? this.query,
        results: results ?? this.results,
        cart: cart ?? this.cart,
      );
}

// The base action from the async_redux docs: typed state plus injected deps.
abstract class AppAction extends ReduxAction<AppState> {
  FakeApi get api => store.dependencies as FakeApi;
}

class SetQuery extends AppAction {
  SetQuery(this.query);
  final String query;

  @override
  AppState reduce() => state.copy(query: query);

  @override
  void after() => dispatch(Search(query));
}

class Search extends AppAction with Debounce {
  Search(this.query);
  final String query;

  @override
  int get debounce => 300;

  // Waiting / failed status is tracked per query, so an old request that is
  // still running never shows as the current one.
  @override
  Object? get statusKey => query;

  @override
  Future<AppState?> reduce() async {
    final found = await api.search(query);
    return query == state.query ? state.copy(results: found) : null;
  }

  @override
  Object? wrapError(Object error, StackTrace stackTrace) =>
      UserException('$error');
}

class AddToCart extends AppAction {
  AddToCart(this.product);
  final Product product;

  @override
  AppState reduce() => state.copy(cart: [...state.cart, product]);
}

extension on BuildContext {
  AppState get state => getState<AppState>();
  R select<R>(R Function(AppState state) selector) =>
      getSelect<AppState, R>(selector);
}

class AsyncReduxShop extends StatefulWidget {
  const AsyncReduxShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<AsyncReduxShop> createState() => _AsyncReduxShopState();
}

class _AsyncReduxShopState extends State<AsyncReduxShop> {
  late final store = Store<AppState>(
    initialState: const AppState(),
    dependencies: (_) => widget.api,
  );

  @override
  void dispose() {
    store.shutdown();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StoreProvider<AppState>(
    store: store,
    child: Column(
      children: [
        SearchField(onChanged: (q) => store.dispatch(SetQuery(q))),
        Builder(
          builder: (context) {
            Builds.hit('badge');
            return Text('Cart: ${context.select((s) => s.cart.length)}');
          },
        ),
        Builder(
          builder: (context) {
            Builds.hit('total');
            return Text('Total: ${context.select((s) => s.total)}');
          },
        ),
        Builder(
          builder: (context) {
            Builds.hit('results');
            final query = context.state.query;
            if (context.isWaiting(Search, statusKey: query)) {
              return const Text('Loading');
            }
            if (context.isFailed(Search, statusKey: query)) {
              return Column(
                children: [
                  Text(
                    'Error: ${context.exceptionFor(Search, statusKey: query)?.message}',
                  ),
                  Button('Retry', onTap: () => context.dispatch(Search(query))),
                ],
              );
            }
            return Column(
              children: [for (final p in context.state.results) ProductRow(p)],
            );
          },
        ),
      ],
    ),
  );
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, {super.key});
  final Product product;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    return Button(
      'Add ${product.id}',
      onTap: () => context.dispatch(AddToCart(product)),
    );
  }
}
