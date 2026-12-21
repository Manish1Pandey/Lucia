import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:signals_flutter/signals_flutter.dart';

import '../shared.dart';

class SignalsExpertShop extends StatefulWidget {
  const SignalsExpertShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<SignalsExpertShop> createState() => _SignalsExpertShopState();
}

class _SignalsExpertShopState extends State<SignalsExpertShop> {
  final query = signal('');
  // computedAsync re-runs on every query change and keeps only the newest
  // answer, so a late, stale answer can never win.
  late final results = computedAsync<List<Product>>(
    () => switch (query.value) {
      '' => Future.value(const []),
      final q => widget.api.search(q),
    },
    options: const AsyncSignalOptions(initialValue: []),
  );
  final cart = listSignal<Product>([]);
  Timer? debounce;

  void search(String value) {
    debounce?.cancel();
    debounce = Timer(
      const Duration(milliseconds: 300),
      () => query.value = value,
    );
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onChanged: search),
      SignalBuilder(
        builder: (_) {
          Builds.hit('badge');
          return Text('Cart: ${cart.length}');
        },
      ),
      SignalBuilder(
        builder: (_) {
          Builds.hit('total');
          return Text('Total: ${cart.fold(0, (sum, p) => sum + p.price)}');
        },
      ),
      SignalBuilder(
        builder: (_) {
          Builds.hit('results');
          return switch (results.value) {
            AsyncLoading() => const Text('Loading'),
            AsyncError(:final error) => Column(
              children: [
                Text('Error: $error'),
                Button('Retry', onTap: results.reload),
              ],
            ),
            AsyncData(:final value) => Column(
              children: [for (final p in value) ProductRow(p, cart)],
            ),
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
