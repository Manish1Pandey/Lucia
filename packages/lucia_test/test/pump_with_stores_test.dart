// pumpWithStores: Scope.override from lucia_test, disposing at test end.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_test/lucia_test.dart';

typedef Cart = ListCell<String>;

class Shop extends StatelessWidget {
  const Shop({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Scope(
      create: [Cart.new],
      child: Watch((context) => Text('Cart: ${context.of<Cart>().length}')),
    ),
  );
}

class Auth extends Store<String> {
  Auth([super.initial = 'real']);
}

final authRef = StoreRef(Auth.new);

late Cart seeded;
late Auth fakeAuth;
late Cart kept;

void main() {
  testWidgets('seeds the cart the screen creates itself', (tester) async {
    seeded = Cart(['tea', 'plum']);
    await tester.pumpWithStores(const Shop(), stores: [seeded]);
    expect(find.text('Cart: 2'), findsOneWidget);
  });

  test('the seeded store was disposed when that test ended', () {
    expect(seeded.isDisposed, isTrue);
  });

  testWidgets('overrides a StoreRef', (tester) async {
    fakeAuth = Auth('fake');
    await tester.pumpWithStores(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Watch((c) => Text(authRef.of(c).state)),
      ),
      refs: [authRef.overrideWith(fakeAuth)],
    );
    expect(find.text('fake'), findsOneWidget);
    expect(authRef.hasInstance, isFalse);
  });

  test('ref values are disposed too', () {
    expect(fakeAuth.isDisposed, isTrue);
  });

  testWidgets('dispose: false keeps them', (tester) async {
    kept = Cart(['tea']);
    await tester.pumpWithStores(const Shop(), stores: [kept], dispose: false);
    expect(find.text('Cart: 1'), findsOneWidget);
  });

  test('kept store is alive', () {
    expect(kept.isDisposed, isFalse);
    kept.dispose();
  });
}
