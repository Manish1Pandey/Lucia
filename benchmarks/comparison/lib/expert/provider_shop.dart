import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../shared.dart';

// One model; context.select keeps cart adds from rebuilding the results and
// vice versa. FutureBuilder drops the answer of a replaced future, so a late,
// stale answer can never win.
class ShopModel extends ChangeNotifier {
  ShopModel(this.api);
  final FakeApi api;
  final cart = <Product>[];
  Future<List<Product>>? results;
  String _query = '';
  Timer? _debounce;

  void search(String query) {
    _query = query;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), retry);
  }

  void retry() {
    results = api.search(_query);
    notifyListeners();
  }

  void add(Product product) {
    cart.add(product);
    notifyListeners();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

class ProviderExpertShop extends StatelessWidget {
  const ProviderExpertShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (_) => ShopModel(api),
    builder: (context, _) => Column(
      children: [
        SearchField(onChanged: context.read<ShopModel>().search),
        Builder(
          builder: (context) {
            Builds.hit('badge');
            return Text(
              'Cart: ${context.select((ShopModel m) => m.cart.length)}',
            );
          },
        ),
        Builder(
          builder: (context) {
            Builds.hit('total');
            final total = context.select(
              (ShopModel m) => m.cart.fold(0, (sum, p) => sum + p.price),
            );
            return Text('Total: $total');
          },
        ),
        Builder(
          builder: (context) => FutureBuilder(
            future: context.select((ShopModel m) => m.results),
            builder: (context, snapshot) {
              Builds.hit('results');
              return switch (snapshot) {
                AsyncSnapshot(connectionState: ConnectionState.waiting) =>
                  const Text('Loading'),
                AsyncSnapshot(:final error?) => Column(
                  children: [
                    Text('Error: $error'),
                    Button('Retry', onTap: context.read<ShopModel>().retry),
                  ],
                ),
                AsyncSnapshot(:final data) => Column(
                  children: [...?data?.map(ProductRow.new)],
                ),
              };
            },
          ),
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
      onTap: () => context.read<ShopModel>().add(product),
    );
  }
}
