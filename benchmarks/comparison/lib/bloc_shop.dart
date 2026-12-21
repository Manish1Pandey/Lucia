import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:stream_transform/stream_transform.dart';

import 'shared.dart';

sealed class SearchEvent {}

final class QueryChanged extends SearchEvent {
  QueryChanged(this.query);
  final String query;
}

final class RetryRequested extends SearchEvent {}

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

// The recipe from the official bloc examples (github_search).
EventTransformer<E> debounceRestartable<E>(Duration duration) =>
    (events, mapper) => events.debounce(duration).switchMap(mapper);

class SearchBloc extends Bloc<SearchEvent, SearchState> {
  SearchBloc(this.api) : super(const SearchSuccess([])) {
    on<QueryChanged>(
      _onQuery,
      transformer: debounceRestartable(const Duration(milliseconds: 300)),
    );
    on<RetryRequested>((_, emit) => _fetch(emit), transformer: restartable());
  }

  final FakeApi api;
  String _query = '';

  Future<void> _onQuery(QueryChanged event, Emitter<SearchState> emit) {
    _query = event.query;
    return _fetch(emit);
  }

  Future<void> _fetch(Emitter<SearchState> emit) async {
    emit(const SearchLoading());
    try {
      emit(SearchSuccess(await api.search(_query)));
    } catch (error) {
      emit(SearchFailure(error));
    }
  }
}

class CartCubit extends Cubit<List<Product>> {
  CartCubit() : super(const []);
  void add(Product product) => emit([...state, product]);
}

class BlocShop extends StatelessWidget {
  const BlocShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) => MultiBlocProvider(
    providers: [
      BlocProvider(create: (_) => SearchBloc(api)),
      BlocProvider(create: (_) => CartCubit()),
    ],
    child: Builder(
      builder: (context) => Column(
        children: [
          SearchField(
            onChanged: (q) => context.read<SearchBloc>().add(QueryChanged(q)),
          ),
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
          BlocBuilder<SearchBloc, SearchState>(
            builder: (context, state) {
              Builds.hit('results');
              return switch (state) {
                SearchLoading() => const Text('Loading'),
                SearchFailure(:final error) => Column(
                  children: [
                    Text('Error: $error'),
                    Button(
                      'Retry',
                      onTap: () =>
                          context.read<SearchBloc>().add(RetryRequested()),
                    ),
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
