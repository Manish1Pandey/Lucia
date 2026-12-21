// Row 71: two stores of the same type side by side in one Scope, told
// apart by a tagged StoreRef (GetX `tag:`).
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const []);
  void add(String item) => set([...state, item]);
}

final cart = StoreRef(CartStore.new);
final wishlist = StoreRef(CartStore.new, tag: 'wishlist');

void main() {
  tearDown(StoreRef.resetAll);

  testWidgets('one Scope holds both; each ref finds its own', (tester) async {
    late BuildContext inner;
    await tester.pumpWidget(
      Scope(
        create: [cart.create, wishlist.create],
        child: Builder(
          builder: (context) {
            inner = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final c = cart.of(inner);
    final w = wishlist.of(inner);
    expect(identical(c, w), isFalse);
    expect(identical(inner.of<CartStore>(), c), isTrue); // by type: untagged
    w.add('lamp');
    expect(c.state, isEmpty);
    expect(w.state, ['lamp']);
    // Scope-owned, not the app-wide ones.
    expect(identical(w, wishlist.instance), isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(w.isDisposed, isTrue);
    expect(c.isDisposed, isTrue);
  });

  testWidgets('a tagged ref without a Scope entry uses its app-wide store', (
    tester,
  ) async {
    late BuildContext inner;
    await tester.pumpWidget(
      Scope(
        create: [cart.create],
        child: Builder(
          builder: (context) {
            inner = context;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(identical(wishlist.of(inner), wishlist.instance), isTrue);
    expect(identical(cart.of(inner), cart.instance), isFalse);
  });

  testWidgets('read() inside a factory finds the tagged store', (tester) async {
    late BuildContext inner;
    await tester.pumpWidget(
      Scope(
        create: [
          wishlist.create,
          () => Cell<int>(wishlist.read().state.length),
        ],
        child: Builder(
          builder: (context) {
            inner = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final scoped = wishlist.of(inner)..add('x');
    expect(scoped.state, ['x']);
    expect(inner.of<Cell<int>>().state, 1);
  });
}
