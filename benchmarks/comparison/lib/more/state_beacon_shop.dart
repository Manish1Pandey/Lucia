import 'package:flutter/widgets.dart';
import 'package:state_beacon/state_beacon.dart';

import '../shared.dart';

class StateBeaconShop extends StatefulWidget {
  const StateBeaconShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<StateBeaconShop> createState() => _StateBeaconShopState();
}

class _StateBeaconShopState extends State<StateBeaconShop> {
  final b = BeaconGroup();
  late final query = b.debounced(
    '',
    duration: const Duration(milliseconds: 300),
  );
  // A new query cancels the running future: latest wins.
  late final results = b.future(() {
    final q = query.value;
    return q.isEmpty ? Future.value(const <Product>[]) : widget.api.search(q);
  });
  late final cart = b.list<Product>([]);
  late final total = b.derived(() => cart.value.fold(0, (s, p) => s + p.price));

  @override
  void dispose() {
    b.disposeAll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onChanged: query.set),
      Builder(
        builder: (context) {
          Builds.hit('badge');
          return Text('Cart: ${cart.watch(context).length}');
        },
      ),
      Builder(
        builder: (context) {
          Builds.hit('total');
          return Text('Total: ${total.watch(context)}');
        },
      ),
      Builder(
        builder: (context) {
          Builds.hit('results');
          return switch (results.watch(context)) {
            AsyncData(:final value) => Column(
              children: [for (final p in value) ProductRow(p, cart)],
            ),
            AsyncError(:final error) => Column(
              children: [
                Text('Error: $error'),
                Button('Retry', onTap: results.reset),
              ],
            ),
            _ => const Text('Loading'),
          };
        },
      ),
    ],
  );
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, this.cart, {super.key});
  final Product product;
  final ListBeacon<Product> cart;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    return Button('Add ${product.id}', onTap: () => cart.add(product));
  }
}
