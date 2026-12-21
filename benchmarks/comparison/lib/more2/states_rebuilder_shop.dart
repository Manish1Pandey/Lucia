import 'package:flutter/widgets.dart';
import 'package:states_rebuilder/states_rebuilder.dart';

import '../shared.dart';

class Shop {
  Shop(this.api);
  final FakeApi api;
  final query = RM.inject(() => '');
  // Re-fetches 300 ms after the query stops changing; a newer future
  // replaces an older one, whose late answer is dropped.
  late final results = RM.injectFuture<List<Product>>(
    () =>
        query.state.isEmpty ? Future.value(const []) : api.search(query.state),
    dependsOn: DependsOn({query}, debounceDelay: 300),
  );
  final cart = RM.inject<List<Product>>(() => const []);
  late final total = RM.inject<int>(
    () => cart.state.fold(0, (sum, p) => sum + p.price),
    dependsOn: DependsOn({cart}),
  );

  void add(Product p) => cart.state = [...cart.state, p];

  void dispose() {
    for (final rm in [results, total, query, cart]) {
      rm.dispose();
    }
  }
}

class StatesRebuilderShop extends StatefulWidget {
  const StatesRebuilderShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<StatesRebuilderShop> createState() => _StatesRebuilderShopState();
}

class _StatesRebuilderShopState extends State<StatesRebuilderShop> {
  late final shop = Shop(widget.api);

  @override
  void dispose() {
    shop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onChanged: (q) => shop.query.state = q),
      OnReactive(() {
        Builds.hit('badge');
        return Text('Cart: ${shop.cart.state.length}');
      }),
      OnReactive(() {
        Builds.hit('total');
        return Text('Total: ${shop.total.state}');
      }),
      OnReactive(() {
        Builds.hit('results');
        return shop.results.onAll(
          onWaiting: () => const Text('Loading'),
          onError: (error, refresh) => Column(
            children: [
              Text('Error: $error'),
              Button('Retry', onTap: refresh),
            ],
          ),
          onData: (found) =>
              Column(children: [for (final p in found) ProductRow(p, shop)]),
        );
      }),
    ],
  );
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, this.shop, {super.key});
  final Product product;
  final Shop shop;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    return Button('Add ${product.id}', onTap: () => shop.add(product));
  }
}
