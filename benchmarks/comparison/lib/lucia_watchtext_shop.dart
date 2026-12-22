import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

import 'shared.dart';

typedef Results = AsyncCell<List<Product>>;
typedef Cart = ListCell<Product>;

/// The Lucia shop with the opt-in `WatchText` for the two lines that change
/// on every add (cart count and total): the new string goes straight into
/// the text's render object, without rebuilding a widget. Everything else is
/// [LuciaShop]'s code. Used by the row 11 interleaved frame test only.
class LuciaWatchTextShop extends StatelessWidget {
  const LuciaWatchTextShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) => Scope(
    create: [() => Results.data(const []), Cart.new],
    child: Builder(
      builder: (context) {
        final results = context.of<Results>();
        final cart = context.of<Cart>();
        return Column(
          children: [
            SearchField(
              onChanged: (q) => results.loadDebounced(
                const Duration(milliseconds: 300),
                () => api.search(q),
              ),
            ),
            WatchText(() => 'Cart: ${cart.length}'),
            WatchText(
              () => 'Total: ${cart.fold(0, (sum, p) => sum + p.price)}',
            ),
            Watch((_) {
              Builds.hit('results');
              return switch (results.state) {
                AsyncLoading() => const Text('Loading'),
                AsyncError(:final error) => Column(
                  children: [
                    Text('Error: $error'),
                    Button('Retry', onTap: results.reload),
                  ],
                ),
                AsyncData(:final value) => Column(
                  children: [
                    for (final p in value)
                      Builder(
                        builder: (_) {
                          Builds.hit('row');
                          return Button(
                            'Add ${p.id}',
                            onTap: () => cart.add(p),
                          );
                        },
                      ),
                  ],
                ),
              };
            }),
          ],
        );
      },
    ),
  );
}
