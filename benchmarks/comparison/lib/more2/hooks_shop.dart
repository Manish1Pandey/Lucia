import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../shared.dart';

class HooksShop extends HookWidget {
  const HooksShop(this.api, {super.key});
  final FakeApi api;

  @override
  Widget build(BuildContext context) {
    // useValueNotifier creates without listening: only the HookBuilders that
    // call useValueListenable rebuild.
    final query = useValueNotifier('');
    final cart = useValueNotifier(const <Product>[]);
    // Debounce in the callback, not with useDebounced: useDebounced starts its
    // timer when the widget rebuilds, one frame after the keystroke.
    final debounce = useRef<Timer?>(null);
    useEffect(
      () =>
          () => debounce.value?.cancel(),
      const [],
    );
    return Column(
      children: [
        SearchField(
          onChanged: (q) {
            debounce.value?.cancel();
            debounce.value = Timer(
              const Duration(milliseconds: 300),
              () => query.value = q,
            );
          },
        ),
        HookBuilder(
          builder: (_) {
            Builds.hit('badge');
            return Text('Cart: ${useValueListenable(cart).length}');
          },
        ),
        HookBuilder(
          builder: (_) {
            Builds.hit('total');
            final items = useValueListenable(cart);
            final total = useMemoized(
              () => items.fold(0, (sum, p) => sum + p.price),
              [items],
            );
            return Text('Total: $total');
          },
        ),
        HookBuilder(
          builder: (_) {
            Builds.hit('results');
            final q = useValueListenable(query);
            final retries = useState(0);
            // useFuture ignores a future once a newer one replaces it.
            final future = useMemoized(
              () => q.isEmpty ? Future.value(const <Product>[]) : api.search(q),
              [q, retries.value],
            );
            final snap = useFuture(future, preserveState: false);
            if (snap.hasError) {
              return Column(
                children: [
                  Text('Error: ${snap.error}'),
                  Button('Retry', onTap: () => retries.value++),
                ],
              );
            }
            if (!snap.hasData) return const Text('Loading');
            return Column(
              children: [
                for (final p in snap.requireData)
                  ProductRow(p, onAdd: () => cart.value = [...cart.value, p]),
              ],
            );
          },
        ),
      ],
    );
  }
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, {super.key, required this.onAdd});
  final Product product;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    Builds.hit('row');
    return Button('Add ${product.id}', onTap: onAdd);
  }
}
