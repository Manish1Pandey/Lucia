import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:stacked/stacked.dart';

import 'shared.dart';

class ShopViewModel extends BaseViewModel {
  ShopViewModel(this.api);
  final FakeApi api;
  final cart = <Product>[];
  List<Product> results = const [];
  Timer? _debounce;
  String _query = '';
  int _latest = 0;

  int get total => cart.fold(0, (sum, p) => sum + p.price);

  void search(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _fetch(query));
  }

  void retry() => _fetch(_query);

  void add(Product p) {
    cart.add(p);
    notifyListeners();
  }

  // stacked has no debounce or cancel helper: a ticket drops stale answers.
  Future<void> _fetch(String query) async {
    _query = query;
    final ticket = ++_latest;
    setError(null);
    setBusy(true);
    try {
      final found = await api.search(query);
      if (ticket == _latest) results = found;
    } catch (e) {
      if (ticket == _latest) setError(e);
    } finally {
      if (ticket == _latest) setBusy(false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

class StackedShop extends StatelessWidget {
  const StackedShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(
    BuildContext context,
  ) => ViewModelBuilder<ShopViewModel>.nonReactive(
    viewModelBuilder: () => ShopViewModel(api),
    builder: (context, vm, _) => Column(
      children: [
        SearchField(onChanged: vm.search),
        SelectorViewModelBuilder<ShopViewModel, int>(
          selector: (vm) => vm.cart.length,
          builder: (_, length, _) {
            Builds.hit('badge');
            return Text('Cart: $length');
          },
        ),
        SelectorViewModelBuilder<ShopViewModel, int>(
          selector: (vm) => vm.total,
          builder: (_, total, _) {
            Builds.hit('total');
            return Text('Total: $total');
          },
        ),
        SelectorViewModelBuilder<ShopViewModel, (bool, Object?, List<Product>)>(
          selector: (vm) => (vm.isBusy, vm.modelError, vm.results),
          builder: (_, state, _) {
            Builds.hit('results');
            return switch (state) {
              (true, _, _) => const Text('Loading'),
              (_, final Object error, _) => Column(
                children: [
                  Text('Error: $error'),
                  Button('Retry', onTap: vm.retry),
                ],
              ),
              (_, _, final value) => Column(
                children: [
                  for (final p in value)
                    Builder(
                      builder: (_) {
                        Builds.hit('row');
                        return Button('Add ${p.id}', onTap: () => vm.add(p));
                      },
                    ),
                ],
              ),
            };
          },
        ),
      ],
    ),
  );
}
