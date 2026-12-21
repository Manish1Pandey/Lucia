import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_redux/flutter_redux.dart';
import 'package:redux/redux.dart';

import 'shared.dart';

class ShopState {
  const ShopState({
    this.query = '',
    this.loading = false,
    this.error,
    this.results = const [],
    this.cart = const [],
  });
  final String query;
  final bool loading;
  final Object? error;
  final List<Product> results;
  final List<Product> cart;

  ShopState copyWith({
    String? query,
    bool? loading,
    Object? Function()? error,
    List<Product>? results,
    List<Product>? cart,
  }) => ShopState(
    query: query ?? this.query,
    loading: loading ?? this.loading,
    error: error == null ? this.error : error(),
    results: results ?? this.results,
    cart: cart ?? this.cart,
  );
}

sealed class ShopAction {}

class QueryChanged extends ShopAction {
  QueryChanged(this.query);
  final String query;
}

class RetryPressed extends ShopAction {}

class SearchStarted extends ShopAction {}

class SearchDone extends ShopAction {
  SearchDone(this.results);
  final List<Product> results;
}

class SearchFailed extends ShopAction {
  SearchFailed(this.error);
  final Object error;
}

class ProductAdded extends ShopAction {
  ProductAdded(this.product);
  final Product product;
}

ShopState shopReducer(ShopState state, dynamic action) => switch (action) {
  QueryChanged(:final query) => state.copyWith(query: query),
  SearchStarted() => state.copyWith(loading: true, error: () => null),
  SearchDone(:final results) => state.copyWith(
    loading: false,
    results: results,
  ),
  SearchFailed(:final error) => state.copyWith(
    loading: false,
    error: () => error,
  ),
  ProductAdded(:final product) => state.copyWith(
    cart: [...state.cart, product],
  ),
  _ => state,
};

class SearchMiddleware extends MiddlewareClass<ShopState> {
  SearchMiddleware(this.api);
  final FakeApi api;
  Timer? _debounce;
  int _latest = 0;

  @override
  dynamic call(Store<ShopState> store, dynamic action, NextDispatcher next) {
    next(action);
    if (action is QueryChanged) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 300), () => _fetch(store));
    } else if (action is RetryPressed) {
      _fetch(store);
    }
  }

  Future<void> _fetch(Store<ShopState> store) async {
    final token = ++_latest;
    store.dispatch(SearchStarted());
    try {
      final found = await api.search(store.state.query);
      if (token == _latest) store.dispatch(SearchDone(found));
    } catch (e) {
      if (token == _latest) store.dispatch(SearchFailed(e));
    }
  }

  void dispose() => _debounce?.cancel();
}

class ReduxShop extends StatefulWidget {
  const ReduxShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<ReduxShop> createState() => _ReduxShopState();
}

class _ReduxShopState extends State<ReduxShop> {
  late final middleware = SearchMiddleware(widget.api);
  late final store = Store<ShopState>(
    shopReducer,
    initialState: const ShopState(),
    middleware: [middleware.call],
  );

  @override
  void dispose() {
    middleware.dispose();
    store.teardown();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StoreProvider(
    store: store,
    child: Column(
      children: [
        SearchField(onChanged: (q) => store.dispatch(QueryChanged(q))),
        StoreConnector<ShopState, int>(
          distinct: true,
          converter: (s) => s.state.cart.length,
          builder: (_, count) {
            Builds.hit('badge');
            return Text('Cart: $count');
          },
        ),
        StoreConnector<ShopState, int>(
          distinct: true,
          converter: (s) => s.state.cart.fold(0, (sum, p) => sum + p.price),
          builder: (_, total) {
            Builds.hit('total');
            return Text('Total: $total');
          },
        ),
        StoreConnector<ShopState, (bool, Object?, List<Product>)>(
          distinct: true,
          converter: (s) => (s.state.loading, s.state.error, s.state.results),
          builder: (_, view) {
            Builds.hit('results');
            final (loading, error, results) = view;
            if (loading) return const Text('Loading');
            if (error != null) {
              return Column(
                children: [
                  Text('Error: $error'),
                  Button('Retry', onTap: () => store.dispatch(RetryPressed())),
                ],
              );
            }
            return Column(children: [for (final p in results) ProductRow(p)]);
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
      onTap: () => StoreProvider.of<ShopState>(
        context,
        listen: false,
      ).dispatch(ProductAdded(product)),
    );
  }
}
