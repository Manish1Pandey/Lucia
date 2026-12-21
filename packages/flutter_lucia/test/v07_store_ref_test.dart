// FR-70: StoreRef.of(context) and StoreRef.read() inside Scope factories.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class Auth extends Store<String> {
  Auth([super.initial = 'ana']);
}

class FakeAuth extends Auth {
  FakeAuth() : super('fake');
}

class Cart extends Store<int> {
  Cart(this.auth) : super(0);
  final Auth auth;
}

class Product extends Store<String> {
  Product(String id) : super('app:$id');
}

class ScopedProduct extends Product {
  ScopedProduct(String id) : super(id) {
    set('scope:$id');
  }
}

final product = StoreRef.family(Product.new);
final live = StoreRef(() => Auth('live'), autoDispose: true);

final auth = StoreRef(Auth.new);
final cart = StoreRef(() => Cart(auth.read()));

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

Widget _reader(void Function(BuildContext) read) => Builder(
  builder: (context) {
    read(context);
    return const SizedBox();
  },
);

void main() {
  tearDown(StoreRef.resetAll);

  testWidgets('without a Scope, of(context) gives the app-wide instance', (
    tester,
  ) async {
    late Auth seen;
    await tester.pumpWidget(_app(_reader((c) => seen = auth.of(c))));
    expect(seen, same(auth.instance));
    expect(seen.state, 'ana');
  });

  testWidgets('a Scope that provides the type wins, and a fake replaces it', (
    tester,
  ) async {
    late Auth scoped;
    late Auth faked;
    late Auth outside;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            Scope(
              create: [auth.create],
              child: _reader((c) => scoped = auth.of(c)),
            ),
            Scope(
              create: [FakeAuth.new],
              child: _reader((c) => faked = auth.of(c)),
            ),
            _reader((c) => outside = auth.of(c)),
          ],
        ),
      ),
    );
    expect(scoped, isNot(same(auth.instance)));
    expect(faked.state, 'fake');
    expect(outside, same(auth.instance));
  });

  testWidgets('read() inside a Scope factory finds the scoped store', (
    tester,
  ) async {
    late Cart scopedCart;
    await tester.pumpWidget(
      _app(
        Scope(
          create: [FakeAuth.new],
          child: Scope(
            create: [cart.create],
            child: _reader((c) => scopedCart = cart.of(c)),
          ),
        ),
      ),
    );
    expect(scopedCart.auth.state, 'fake');
    expect(auth.hasInstance, isFalse, reason: 'no app-wide Auth was made');
  });

  testWidgets('scoped stores are disposed with their Scope, app-wide stay', (
    tester,
  ) async {
    late Auth scoped;
    await tester.pumpWidget(
      _app(
        Scope(
          create: [auth.create],
          child: _reader((c) => scoped = auth.of(c)),
        ),
      ),
    );
    final appWide = auth.instance;
    await tester.pumpWidget(_app(const SizedBox()));
    expect(scoped.isDisposed, isTrue);
    expect(appWide.isDisposed, isFalse);
  });

  testWidgets('families: a Scope family wins per key, else app-wide', (
    tester,
  ) async {
    late Product inScope;
    late Product appWide;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            Scope(
              create: [ScopedProduct.new],
              child: _reader((c) => inScope = product('p1').of(c)),
            ),
            _reader((c) => appWide = product('p1').of(c)),
          ],
        ),
      ),
    );
    expect(inScope.state, 'scope:p1');
    expect(appWide.state, 'app:p1');
    expect(appWide, same(product('p1').instance));
  });

  testWidgets('autoDispose: the app-wide store goes when its Watch leaves', (
    tester,
  ) async {
    late Auth seen;
    await tester.pumpWidget(
      _app(
        Watch((c) {
          seen = live.of(c);
          return Text(seen.state);
        }),
      ),
    );
    await tester.pump();
    expect(seen.isDisposed, isFalse);
    await tester.pumpWidget(_app(const SizedBox()));
    await tester.pump();
    expect(seen.isDisposed, isTrue);
    expect(live.hasInstance, isFalse);
  });
}
