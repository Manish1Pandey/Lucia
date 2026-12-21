import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'shared.dart';

// BLoC's lighter style: Cubits only, debounce and latest-wins by hand.
sealed class SearchState {
  const SearchState();
}

final class SearchLoading extends SearchState {
  const SearchLoading();
}

final class SearchSuccess extends SearchState {
  const SearchSuccess(this.products);
  final List<Product> products;
}

final class SearchFailure extends SearchState {
  const SearchFailure(this.error);
  final Object error;
}

class SearchCubit extends Cubit<SearchState> {
  SearchCubit(this.api) : super(const SearchSuccess([]));
  final FakeApi api;
  String _query = '';
  Timer? _debounce;
  int _latest = 0;

  void search(String query) {
    _query = query;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), retry);
  }

  Future<void> retry() async {
    final token = ++_latest;
    emit(const SearchLoading());
    try {
      final found = await api.search(_query);
      if (token == _latest) emit(SearchSuccess(found));
    } catch (error) {
      if (token == _latest) emit(SearchFailure(error));
    }
  }

  @override
  Future<void> close() {
    _debounce?.cancel();
    return super.close();
  }
}

class CartCubit extends Cubit<List<Product>> {
  CartCubit() : super(const []);
  void add(Product product) => emit([...state, product]);
}

class BlocCubitShop extends StatelessWidget {
  const BlocCubitShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) => MultiBlocProvider(
    providers: [
      BlocProvider(create: (_) => SearchCubit(api)),
      BlocProvider(create: (_) => CartCubit()),
    ],
    child: Builder(
      builder: (context) => Column(
        children: [
          SearchField(onChanged: context.read<SearchCubit>().search),
          BlocSelector<CartCubit, List<Product>, int>(
            selector: (cart) => cart.length,
            builder: (context, count) {
              Builds.hit('badge');
              return Text('Cart: $count');
            },
          ),
          BlocSelector<CartCubit, List<Product>, int>(
            selector: (cart) => cart.fold(0, (sum, p) => sum + p.price),
            builder: (context, total) {
              Builds.hit('total');
              return Text('Total: $total');
            },
          ),
          BlocBuilder<SearchCubit, SearchState>(
            builder: (context, state) {
              Builds.hit('results');
              return switch (state) {
                SearchLoading() => const Text('Loading'),
                SearchFailure(:final error) => Column(
                  children: [
                    Text('Error: $error'),
                    Button('Retry', onTap: context.read<SearchCubit>().retry),
                  ],
                ),
                SearchSuccess(:final products) => Column(
                  children: [for (final p in products) ProductRow(p)],
                ),
              };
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
      onTap: () => context.read<CartCubit>().add(product),
    );
  }
}
