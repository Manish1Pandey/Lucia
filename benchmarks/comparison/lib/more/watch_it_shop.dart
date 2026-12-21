import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:watch_it/watch_it.dart';

import '../shared.dart';

typedef Results = AsyncSnapshot<List<Product>>;

class ShopManager {
  ShopManager(this.api);
  final FakeApi api;
  final results = ValueNotifier(const Results.withData(.done, []));
  final cart = ValueNotifier(const <Product>[]);
  String _query = '';
  int _latest = 0;
  Timer? _debounce;

  void search(String q) {
    _query = q;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), fetch);
  }

  Future<void> fetch() async {
    final token = ++_latest;
    results.value = const Results.waiting();
    try {
      final found = await api.search(_query);
      if (token == _latest) results.value = Results.withData(.done, found);
    } catch (e) {
      if (token == _latest) results.value = Results.withError(.done, e);
    }
  }

  void dispose() => _debounce?.cancel();
}

class WatchItShop extends WatchingWidget {
  const WatchItShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) {
    pushScope(
      init: (di) => di.registerSingleton<ShopManager>(
        ShopManager(api),
        dispose: (m) => m.dispose(),
      ),
    );
    final r = watchValue((ShopManager m) => m.results);
    Builds.hit('results');
    return Column(
      children: [
        SearchField(onChanged: di<ShopManager>().search),
        const CartSummary(),
        if (r.connectionState == .waiting)
          const Text('Loading')
        else if (r.hasError) ...[
          Text('Error: ${r.error}'),
          Button('Retry', onTap: di<ShopManager>().fetch),
        ] else
          for (final p in r.data!) ProductRow(p),
      ],
    );
  }
}

class CartSummary extends WatchingWidget {
  const CartSummary({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = watchValue((ShopManager m) => m.cart);
    Builds.hit('badge');
    Builds.hit('total');
    return Column(
      children: [
        Text('Cart: ${cart.length}'),
        Text('Total: ${cart.fold(0, (sum, p) => sum + p.price)}'),
      ],
    );
  }
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, {super.key});
  final Product product;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    final cart = di<ShopManager>().cart;
    return Button(
      'Add ${product.id}',
      onTap: () => cart.value = [...cart.value, product],
    );
  }
}
