import 'dart:async';

import 'package:flutter/widgets.dart';

import '../shared.dart';

typedef Results = AsyncSnapshot<List<Product>>;

class PlainShop extends StatefulWidget {
  const PlainShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<PlainShop> createState() => _PlainShopState();
}

class _PlainShopState extends State<PlainShop> {
  final results = ValueNotifier(const Results.withData(.done, []));
  final cart = ValueNotifier(const <Product>[]);
  String query = '';
  int latest = 0;
  Timer? debounce;

  void search(String q) {
    query = q;
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 300), fetch);
  }

  Future<void> fetch() async {
    final token = ++latest;
    results.value = const Results.waiting();
    try {
      final found = await widget.api.search(query);
      if (token == latest) results.value = Results.withData(.done, found);
    } catch (e) {
      if (token == latest) results.value = Results.withError(.done, e);
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    results.dispose();
    cart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onChanged: search),
      ValueListenableBuilder(
        valueListenable: cart,
        builder: (_, items, _) {
          Builds.hit('badge');
          return Text('Cart: ${items.length}');
        },
      ),
      ValueListenableBuilder(
        valueListenable: cart,
        builder: (_, items, _) {
          Builds.hit('total');
          return Text('Total: ${items.fold(0, (sum, p) => sum + p.price)}');
        },
      ),
      ValueListenableBuilder(
        valueListenable: results,
        builder: (_, r, _) {
          Builds.hit('results');
          if (r.connectionState == .waiting) return const Text('Loading');
          if (r.hasError) {
            return Column(
              children: [
                Text('Error: ${r.error}'),
                Button('Retry', onTap: fetch),
              ],
            );
          }
          return Column(
            children: [for (final p in r.data!) ProductRow(p, cart)],
          );
        },
      ),
    ],
  );
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, this.cart, {super.key});
  final Product product;
  final ValueNotifier<List<Product>> cart;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    return Button(
      'Add ${product.id}',
      onTap: () => cart.value = [...cart.value, product],
    );
  }
}
