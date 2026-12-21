import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:signals_flutter/signals_flutter.dart';

import 'shared.dart';

class Shop {
  Shop(this.api);
  final FakeApi api;
  final query = signal('');
  // computedAsync, not computedFrom: computedFrom fetched twice per change.
  late final results = computedAsync<List<Product>>(() {
    final q = query.value;
    return q.isEmpty ? Future.value(const <Product>[]) : api.search(q);
  });
  final cart = listSignal<Product>([]);
  late final total = computed(() => cart.fold(0, (sum, p) => sum + p.price));
  Timer? _debounce;

  void search(String value) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => query.value = value,
    );
  }

  void dispose() => _debounce?.cancel();
}

class SignalsShop extends StatefulWidget {
  const SignalsShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<SignalsShop> createState() => _SignalsShopState();
}

class _SignalsShopState extends State<SignalsShop> {
  late final shop = Shop(widget.api);

  @override
  void dispose() {
    shop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onChanged: shop.search),
      SignalBuilder(
        builder: (_) {
          Builds.hit('badge');
          return Text('Cart: ${shop.cart.length}');
        },
      ),
      SignalBuilder(
        builder: (_) {
          Builds.hit('total');
          return Text('Total: ${shop.total.value}');
        },
      ),
      SignalBuilder(
        builder: (_) {
          Builds.hit('results');
          return switch (shop.results.value) {
            AsyncData(:final value) => Column(
              children: [for (final p in value) ProductRow(p, shop)],
            ),
            AsyncError(:final error) => Column(
              children: [
                Text('Error: $error'),
                Button('Retry', onTap: shop.results.reload),
              ],
            ),
            AsyncLoading() => const Text('Loading'),
          };
        },
      ),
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
    return Button('Add ${product.id}', onTap: () => shop.cart.add(product));
  }
}
