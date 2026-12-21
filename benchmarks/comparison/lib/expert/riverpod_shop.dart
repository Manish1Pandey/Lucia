import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared.dart';

final apiProvider = Provider<FakeApi>((ref) => throw UnimplementedError());

class Query extends Notifier<String> {
  @override
  String build() => '';
  void set(String query) => state = query;
}

final queryProvider = NotifierProvider<Query, String>(Query.new);

// Debounce the Riverpod way: wait, then give up if a newer query disposed us.
final resultsProvider = FutureProvider.autoDispose((ref) async {
  final query = ref.watch(queryProvider);
  if (query.isEmpty) return const <Product>[];
  await Future<void>.delayed(const Duration(milliseconds: 300));
  if (!ref.mounted) throw StateError('cancelled');
  return ref.read(apiProvider).search(query);
});

class Cart extends Notifier<List<Product>> {
  @override
  List<Product> build() => const [];
  void add(Product product) => state = [...state, product];
}

final cartProvider = NotifierProvider<Cart, List<Product>>(Cart.new);

class RiverpodExpertShop extends StatelessWidget {
  const RiverpodExpertShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) => ProviderScope(
    retry: (_, _) => null, // show the error and wait for Retry
    overrides: [apiProvider.overrideWithValue(api)],
    child: Consumer(
      builder: (context, ref, _) => Column(
        children: [
          SearchField(onChanged: ref.read(queryProvider.notifier).set),
          Consumer(
            builder: (context, ref, _) {
              Builds.hit('badge');
              return Text('Cart: ${ref.watch(cartProvider).length}');
            },
          ),
          Consumer(
            builder: (context, ref, _) {
              Builds.hit('total');
              final total = ref.watch(
                cartProvider.select(
                  (c) => c.fold(0, (sum, p) => sum + p.price),
                ),
              );
              return Text('Total: $total');
            },
          ),
          Consumer(
            builder: (context, ref, _) {
              Builds.hit('results');
              return switch (ref.watch(resultsProvider)) {
                AsyncData(:final value) => Column(
                  children: [
                    for (final p in value)
                      Builder(
                        builder: (_) {
                          Builds.hit('row');
                          return Button(
                            'Add ${p.id}',
                            onTap: () => ref.read(cartProvider.notifier).add(p),
                          );
                        },
                      ),
                  ],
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
