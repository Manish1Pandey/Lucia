import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_redux/flutter_redux.dart';
import 'package:redux/redux.dart';

import '../shared.dart';

typedef Results = AsyncSnapshot<List<Product>>;
typedef ShopState = ({String query, Results results, List<Product> cart});

class QueryChanged {
  const QueryChanged(this.query);
  final String query;
}

class Fetch {}

class Fetched {
  const Fetched(this.results);
  final Results results;
}

class Added {
  const Added(this.product);
  final Product product;
}

ShopState reducer(ShopState s, dynamic action) => switch (action) {
  QueryChanged(:final query) => (
    query: query,
    results: s.results,
    cart: s.cart,
  ),
  Fetched(:final results) => (query: s.query, results: results, cart: s.cart),
  Added(:final product) => (
    query: s.query,
    results: s.results,
    cart: [...s.cart, product],
  ),
  _ => s,
};

class ReduxExpertShop extends StatefulWidget {
  const ReduxExpertShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<ReduxExpertShop> createState() => _ReduxExpertShopState();
}

class _ReduxExpertShopState extends State<ReduxExpertShop> {
  Timer? _debounce;
  Future<List<Product>>? _latest;
  late final store = Store<ShopState>(
    reducer,
    initialState: (query: '', results: const .withData(.done, []), cart: []),
    middleware: [_search],
  );

  // Side effects live in middleware: debounce, fetch, latest answer wins.
  Future<void> _search(
    Store<ShopState> store,
    dynamic action,
    NextDispatcher next,
  ) async {
    next(action);
    if (action is QueryChanged) {
      _debounce?.cancel();
      _debounce = Timer(
        const Duration(milliseconds: 300),
        () => store.dispatch(Fetch()),
      );
    }
    if (action is! Fetch) return;
    final request = _latest = widget.api.search(store.state.query);
    store.dispatch(const Fetched(.waiting()));
    final result = await request.then<Results>(
      (found) => .withData(.done, found),
      onError: (Object error) => Results.withError(.done, error),
    );
    if (request == _latest && mounted) store.dispatch(Fetched(result));
  }

  @override
  void dispose() {
    _debounce?.cancel();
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
        StoreConnector<ShopState, Results>(
          distinct: true,
          converter: (s) => s.state.results,
          builder: (_, results) {
            Builds.hit('results');
            return switch (results) {
              Results(connectionState: .waiting) => const Text('Loading'),
              Results(:final error?) => Column(
                children: [
                  Text('Error: $error'),
                  Button('Retry', onTap: () => store.dispatch(Fetch())),
                ],
              ),
              Results(:final requireData) => Column(
                children: [
                  for (final p in requireData)
                    Builder(
                      builder: (_) {
                        Builds.hit('row');
                        return Button(
                          'Add ${p.id}',
                          onTap: () => store.dispatch(Added(p)),
                        );
                      },
                    ),
                ],
              ),
            };
          },
        ),
      ],
    ),
  );
}
