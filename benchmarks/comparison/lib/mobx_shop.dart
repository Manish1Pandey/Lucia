import 'package:flutter/widgets.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';

import 'shared.dart';

part 'mobx_shop.g.dart';

class SearchStore = _SearchStore with _$SearchStore;

abstract class _SearchStore with Store {
  _SearchStore(this.api) {
    _stop = reaction((_) => query, (_) => retry(), debounce: 300);
  }
  final FakeApi api;
  late final ReactionDisposer _stop;

  @observable
  String query = '';

  @observable
  ObservableFuture<List<Product>> results = ObservableFuture.value(const []);

  @action
  void search(String value) => query = value;

  @action
  void retry() => results = ObservableFuture(api.search(query));

  void dispose() => _stop();
}

class CartStore = _CartStore with _$CartStore;

abstract class _CartStore with Store {
  final items = ObservableList<Product>();

  @computed
  int get total => items.fold(0, (sum, p) => sum + p.price);

  @action
  void add(Product product) => items.add(product);
}

class MobxShop extends StatefulWidget {
  const MobxShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<MobxShop> createState() => _MobxShopState();
}

class _MobxShopState extends State<MobxShop> {
  late final search = SearchStore(widget.api);
  final cart = CartStore();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onChanged: search.search),
      Observer(
        builder: (_) {
          Builds.hit('badge');
          return Text('Cart: ${cart.items.length}');
        },
      ),
      Observer(
        builder: (_) {
          Builds.hit('total');
          return Text('Total: ${cart.total}');
        },
      ),
      Observer(
        builder: (_) {
          Builds.hit('results');
          final results = search.results;
          return switch (results.status) {
            FutureStatus.pending => const Text('Loading'),
            FutureStatus.rejected => Column(
              children: [
                Text('Error: ${results.error}'),
                Button('Retry', onTap: search.retry),
              ],
            ),
            FutureStatus.fulfilled => Column(
              children: [for (final p in results.value!) ProductRow(p, cart)],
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
  final CartStore cart;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    return Button('Add ${product.id}', onTap: () => cart.add(product));
  }
}
