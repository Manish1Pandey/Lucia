import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'shared.dart';

final apiProvider = Provider<FakeApi>((ref) => throw UnimplementedError());

class QueryNotifier extends Notifier<String> {
  @override
  String build() => '';
  void set(String query) => state = query;
}

final queryProvider = NotifierProvider<QueryNotifier, String>(
  QueryNotifier.new,
);

final resultsProvider = FutureProvider.autoDispose<List<Product>>((ref) async {
  final query = ref.watch(queryProvider);
  if (query.isEmpty) return const [];
  await Future<void>.delayed(const Duration(milliseconds: 300));
  if (!ref.mounted) throw StateError('cancelled');
  return ref.read(apiProvider).search(query);
});

class CartNotifier extends Notifier<List<Product>> {
  @override
  List<Product> build() => const [];
  void add(Product product) => state = [...state, product];
}

final cartProvider = NotifierProvider<CartNotifier, List<Product>>(
  CartNotifier.new,
);

final totalProvider = Provider<int>(
  (ref) => ref.watch(cartProvider).fold(0, (sum, p) => sum + p.price),
);

class RiverpodShop extends StatelessWidget {
  const RiverpodShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) => ProviderScope(
    // Riverpod 3 retries failed providers by default; switched off so all
    // four versions show the error and wait for the Retry button.
    retry: (_, _) => null,
    overrides: [apiProvider.overrideWithValue(api)],
    child: Consumer(
      builder: (context, ref, _) => Column(
        children: [
          SearchField(onChanged: ref.read(queryProvider.notifier).set),
          Consumer(
            builder: (context, ref, _) {
              Builds.hit('badge');
              return Text(
                'Cart: ${ref.watch(cartProvider.select((c) => c.length))}',
              );
            },
          ),
          Consumer(
            builder: (context, ref, _) {
              Builds.hit('total');
              return Text('Total: ${ref.watch(totalProvider)}');
            },
          ),
          Consumer(
            builder: (context, ref, _) {
              Builds.hit('results');
              return switch (ref.watch(resultsProvider)) {
                AsyncData(:final value) => Column(
                  children: [for (final p in value) ProductRow(p)],
                ),
                AsyncError(:final error) => Column(
                  children: [
                    Text('Error: $error'),
                    Button(
                      'Retry',
                      onTap: () => ref.invalidate(resultsProvider),
                    ),
                  ],
                ),
                _ => const Text('Loading'),
              };
            },
          ),
        ],
      ),
    ),
  );
}

class ProductRow extends ConsumerWidget {
  const ProductRow(this.product, {super.key});
  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Builds.hit('row');
    return Button(
      'Add ${product.id}',
      onTap: () => ref.read(cartProvider.notifier).add(product),
    );
  }
}
