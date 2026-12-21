// Riverpod app code shared by the Riverpod stacks.
import 'package:riverpod/riverpod.dart';

// setup:begin
/// Riverpod has no action names: the store records the running one.
/// (Riverpod 3's experimental `Mutation(label:)` reaches observers too,
/// but only through async `mutation.run(ref, ...)`.)
abstract final class Actions {
  static String current = '<none>';
  static R run<R>(String name, R Function() body) {
    final before = current;
    current = name;
    try {
      return body();
    } finally {
      current = before;
    }
  }
}
// setup:end

class CartStore extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  void add(String item) => Actions.run('add', () => state = [...state, item]);
  void clear() => Actions.run('clear', () => state = const []);
  void checkout() => Actions.run('checkout', () => state = const []);
}

final cartProvider = NotifierProvider<CartStore, List<String>>(
  CartStore.new,
  name: 'CartStore',
);

Map<String, Object?>? analyticsFor(String action, Object? before) =>
    action == 'checkout' ? {'items': (before as List).length} : null;
