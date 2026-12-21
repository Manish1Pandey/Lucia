import 'package:flutter/widgets.dart';
import 'package:flutter_solidart/flutter_solidart.dart';

import '../shared.dart';

class SolidartShop extends StatefulWidget {
  const SolidartShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<SolidartShop> createState() => _SolidartShopState();
}

class _SolidartShopState extends State<SolidartShop> {
  final query = Signal('');
  // Resource.stream, not Resource(fetcher): a refresh cancels the previous
  // stream (latest wins); the fetcher form lets a late answer overwrite.
  late final results = Resource.stream(
    () => query.value.isEmpty
        ? Stream.value(const <Product>[])
        : widget.api.search(query.value).asStream(),
    source: query,
    debounceDelay: const Duration(milliseconds: 300),
    useRefreshing: false,
  );
  final cart = ListSignal<Product>([]);
  late final total = Computed(() => cart.fold(0, (sum, p) => sum + p.price));

  @override
  void dispose() {
    query.dispose();
    results.dispose();
    cart.dispose();
    total.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onChanged: (q) => query.value = q),
      SignalBuilder(
        builder: (_, _) {
          Builds.hit('badge');
          return Text('Cart: ${cart.length}');
        },
      ),
      SignalBuilder(
        builder: (_, _) {
          Builds.hit('total');
          return Text('Total: ${total.value}');
        },
      ),
      SignalBuilder(
        builder: (_, _) {
          Builds.hit('results');
          return switch (results.state) {
            ResourceReady(:final value) => Column(
              children: [for (final p in value) ProductRow(p, cart)],
            ),
            ResourceError(:final error) => Column(
              children: [
                Text('Error: $error'),
                Button('Retry', onTap: results.refresh),
              ],
            ),
            ResourceLoading() => const Text('Loading'),
          };
        },
      ),
    ],
  );
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, this.cart, {super.key});
  final Product product;
  final ListSignal<Product> cart;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    return Button('Add ${product.id}', onTap: () => cart.add(product));
  }
}
