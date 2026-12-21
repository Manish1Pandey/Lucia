import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'shared.dart';

class SearchModel extends ChangeNotifier {
  SearchModel(this.api);
  final FakeApi api;
  String _query = '';
  Timer? _debounce;
  int _latest = 0;
  bool loading = false;
  Object? error;
  List<Product> results = const [];

  void search(String query) {
    _query = query;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), retry);
  }

  Future<void> retry() async {
    final token = ++_latest;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final found = await api.search(_query);
      if (token == _latest) results = found;
    } catch (e) {
      if (token == _latest) error = e;
    } finally {
      if (token == _latest) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

class CartModel extends ChangeNotifier {
  final List<Product> items = [];
  int get total => items.fold(0, (sum, p) => sum + p.price);

  void add(Product product) {
    items.add(product);
    notifyListeners();
  }
}

class ProviderShop extends StatelessWidget {
  const ProviderShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => SearchModel(api)),
      ChangeNotifierProvider(create: (_) => CartModel()),
    ],
    child: Builder(
      builder: (context) => Column(
        children: [
          SearchField(onChanged: context.read<SearchModel>().search),
          Builder(
            builder: (context) {
              Builds.hit('badge');
              return Text(
                'Cart: ${context.select((CartModel c) => c.items.length)}',
              );
            },
          ),
          Builder(
            builder: (context) {
              Builds.hit('total');
              return Text('Total: ${context.select((CartModel c) => c.total)}');
            },
          ),
          Consumer<SearchModel>(
            builder: (context, search, _) {
              Builds.hit('results');
              if (search.loading) return const Text('Loading');
              final error = search.error;
              if (error != null) {
                return Column(
                  children: [
                    Text('Error: $error'),
                    Button('Retry', onTap: search.retry),
                  ],
                );
              }
              return Column(
                children: [for (final p in search.results) ProductRow(p)],
              );
            },
          ),
        ],
      ),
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
      onTap: () => context.read<CartModel>().add(product),
    );
  }
}
