import 'package:flutter/widgets.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';

import '../shared.dart';

// MobX's documented core API (Observable, Computed, reaction), no codegen.
class MobxExpertShop extends StatefulWidget {
  const MobxExpertShop(this.api, {super.key});
  final FakeApi api;

  @override
  State<MobxExpertShop> createState() => _MobxExpertShopState();
}

class _MobxExpertShopState extends State<MobxExpertShop> {
  final query = Observable('');
  final results = Observable(ObservableFuture.value(const <Product>[]));
  final cart = ObservableList<Product>();
  late final total = Computed(() => cart.fold(0, (sum, p) => sum + p.price));
  late final ReactionDisposer stop;

  // Each search is a new ObservableFuture, so a late old answer is ignored.
  void retry() => runInAction(
    () => results.value = ObservableFuture(widget.api.search(query.value)),
  );

  @override
  void initState() {
    super.initState();
    stop = reaction((_) => query.value, (_) => retry(), debounce: 300);
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onChanged: (q) => runInAction(() => query.value = q)),
      Observer(
        builder: (_) {
          Builds.hit('badge');
          return Text('Cart: ${cart.length}');
        },
      ),
      Observer(
        builder: (_) {
          Builds.hit('total');
          return Text('Total: ${total.value}');
        },
      ),
      Observer(
        builder: (_) {
          Builds.hit('results');
          final future = results.value;
          return switch (future.status) {
            FutureStatus.pending => const Text('Loading'),
            FutureStatus.rejected => Column(
              children: [
                Text('Error: ${future.error}'),
                Button('Retry', onTap: retry),
              ],
            ),
            FutureStatus.fulfilled => Column(
              children: [
                for (final p in future.value!)
                  Builder(
                    builder: (_) {
                      Builds.hit('row');
                      return Button('Add ${p.id}', onTap: () => cart.add(p));
                    },
                  ),
              ],
            ),
          };
        },
      ),
    ],
  );
}
