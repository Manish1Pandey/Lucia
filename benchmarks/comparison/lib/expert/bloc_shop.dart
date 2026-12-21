import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../shared.dart';

// Flutter's own AsyncSnapshot is the loading / data / error state.
typedef Results = AsyncSnapshot<List<Product>>;

class SearchCubit extends Cubit<Results> {
  SearchCubit(this.api) : super(const .withData(.done, []));
  final FakeApi api;
  var _query = '';
  Timer? _debounce;
  Future<List<Product>>? _latest;

  void search(String query) {
    _query = query;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), retry);
  }

  Future<void> retry() async {
    final request = _latest = api.search(_query);
    emit(const .waiting());
    final result = await request.then<Results>(
      (found) => .withData(.done, found),
      onError: (Object error) => Results.withError(.done, error),
    );
    if (request == _latest && !isClosed) emit(result);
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

class BlocExpertShop extends StatelessWidget {
  const BlocExpertShop(this.api, {super.key});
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
          BlocBuilder<SearchCubit, Results>(
            builder: (context, state) {
              Builds.hit('results');
              return switch (state) {
                Results(connectionState: .waiting) => const Text('Loading'),
                Results(:final error?) => Column(
                  children: [
                    Text('Error: $error'),
                    Button('Retry', onTap: context.read<SearchCubit>().retry),
                  ],
                ),
                Results(:final requireData) => Column(
                  children: [
                    for (final p in requireData)
                      Builder(
                        builder: (_) {
                          Builds.hit('row');
                          return Button(
                            'Add ${p.id}',
                            onTap: () => context.read<CartCubit>().add(p),
                          );
                        },
                      ),
                  ],
                ),
              };
            },
          ),
        ],
      ),
    ),
  );
}
