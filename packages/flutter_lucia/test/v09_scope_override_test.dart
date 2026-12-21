// Scope.override: tests seed or fake the stores a screen creates itself.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

typedef Results = AsyncCell<List<String>>;
typedef Cart = ListCell<String>;

int resultsMade = 0;
int cartsMade = 0;

/// Like a real screen: creates its own stores; nothing is passed in.
class Shop extends StatelessWidget {
  const Shop({super.key});

  @override
  Widget build(BuildContext context) => Scope(
    create: [
      () {
        resultsMade++;
        return Results.data(const []);
      },
      () {
        cartsMade++;
        return Cart();
      },
    ],
    child: Builder(
      builder: (context) {
        final results = context.of<Results>();
        final cart = context.of<Cart>();
        return Column(
          children: [
            Watch((_) => Text('Cart: ${cart.length}')),
            Watch(
              (_) => Text(switch (results.state) {
                AsyncData(:final value) => 'Results: ${value.join(',')}',
                AsyncError(:final error) => 'Error: $error',
                AsyncLoading() => 'Loading',
              }),
            ),
          ],
        );
      },
    ),
  );
}

class Auth extends Store<String> {
  Auth([super.initial = 'real']);
}

class FakeAuth extends Auth {
  FakeAuth() : super('subtype');
}

class Session extends Store<String> {
  Session(this.auth) : super('session of ${auth.state}');
  final Auth auth;
}

class Product extends Store<String> {
  Product(this.id) : super('real $id');
  final String id;
}

final authRef = StoreRef(Auth.new);
final sessionRef = StoreRef(() => Session(authRef.read()));
final productRef = StoreRef.family(Product.new);

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

Widget _reader(void Function(BuildContext) read) => Builder(
  builder: (context) {
    read(context);
    return const SizedBox();
  },
);

void main() {
  setUp(() => resultsMade = cartsMade = 0);
  tearDown(StoreRef.resetAll);

  testWidgets('a seeded cart shows on the first frame; no Cart is made', (
    tester,
  ) async {
    final cart = Cart(['tea', 'plum']);
    await tester.pumpWidget(
      _app(Scope.override(stores: [cart], child: const Shop())),
    );
    expect(find.text('Cart: 2'), findsOneWidget);
    expect(cartsMade, 0);
    expect(resultsMade, 1); // not overridden: made as usual
    cart.add('pear');
    await tester.pump();
    expect(find.text('Cart: 3'), findsOneWidget);
  });

  testWidgets('a fake replaces the results AsyncCell', (tester) async {
    final fake = Results.data(const ['fake']);
    await tester.pumpWidget(
      _app(Scope.override(stores: [fake], child: const Shop())),
    );
    expect(find.text('Results: fake'), findsOneWidget);
    expect(resultsMade, 0);
    fake.set(AsyncError(StateError('offline'), StackTrace.empty));
    await tester.pump();
    expect(find.text('Error: Bad state: offline'), findsOneWidget);
  });

  testWidgets('overrides are not disposed by the scope; its own stores are', (
    tester,
  ) async {
    final cart = Cart(['tea']);
    late Results made;
    await tester.pumpWidget(
      _app(
        Scope.override(
          stores: [cart],
          child: Scope(
            create: [() => Results.data(const []), Cart.new],
            child: _reader((c) {
              c.of<Cart>();
              made = c.of<Results>();
            }),
          ),
        ),
      ),
    );
    await tester.pumpWidget(_app(const SizedBox()));
    expect(cart.isDisposed, isFalse);
    expect(made.isDisposed, isTrue);
    cart.dispose();
  });

  testWidgets('nested scopes: a dependency deep inside is replaced', (
    tester,
  ) async {
    final fake = Auth('fake');
    late Session session;
    late Auth auth;
    await tester.pumpWidget(
      _app(
        Scope.override(
          stores: [fake],
          child: Scope(
            create: [Auth.new],
            child: Scope(
              create: [() => Session(Scope.read())],
              child: _reader((c) {
                session = c.of<Session>();
                auth = c.of<Auth>();
              }),
            ),
          ),
        ),
      ),
    );
    expect(auth, same(fake));
    expect(session.auth, same(fake));
    expect(session.state, 'session of fake');
  });

  testWidgets('the nearest override wins', (tester) async {
    final outer = Auth('outer');
    final inner = Auth('inner');
    late Auth a, b;
    await tester.pumpWidget(
      _app(
        Scope.override(
          stores: [outer],
          child: Column(
            children: [
              Scope(create: [Auth.new], child: _reader((c) => a = c.of())),
              Scope.override(
                stores: [inner],
                child: Scope(
                  create: [Auth.new],
                  child: _reader((c) => b = c.of()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(a, same(outer));
    expect(b, same(inner));
  });

  testWidgets('a StoreRef global is replaced by a store or by overrideWith', (
    tester,
  ) async {
    final byStore = Auth('by store');
    final byRef = Auth('by ref');
    late Auth a, b;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            Scope.override(
              stores: [byStore],
              child: _reader((c) => a = authRef.of(c)),
            ),
            Scope.override(
              refs: [authRef.overrideWith(byRef)],
              child: _reader((c) => b = authRef.of(c)),
            ),
          ],
        ),
      ),
    );
    expect(a, same(byStore));
    expect(b, same(byRef));
    expect(authRef.hasInstance, isFalse); // the app-wide one was never made
  });

  testWidgets('ref.read() in a factory and Scope(create: [ref.create])', (
    tester,
  ) async {
    final fakeAuth = Auth('fake');
    final fakeSession = Session(Auth('other'));
    late Session viaFactory, viaCreate;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            Scope.override(
              refs: [authRef.overrideWith(fakeAuth)],
              child: Scope(
                create: [sessionRef.create],
                child: _reader((c) => viaFactory = sessionRef.of(c)),
              ),
            ),
            Scope.override(
              refs: [sessionRef.overrideWith(fakeSession)],
              child: Scope(
                create: [sessionRef.create],
                child: _reader((c) => viaCreate = c.of<Session>()),
              ),
            ),
          ],
        ),
      ),
    );
    expect(viaFactory.auth, same(fakeAuth));
    expect(viaCreate, same(fakeSession));
  });

  testWidgets('one family member is replaced; the others are made', (
    tester,
  ) async {
    final p1 = Product('p1')..set('fake p1');
    late Product global1, global2, scoped1, scoped2, typed1;
    await tester.pumpWidget(
      _app(
        Scope.override(
          refs: [productRef('p1').overrideWith(p1)],
          child: Column(
            children: [
              _reader((c) {
                global1 = productRef('p1').of(c);
                global2 = productRef('p2').of(c);
              }),
              Scope(
                create: [productRef.create],
                child: _reader((c) {
                  scoped1 = c.of<Product>('p1');
                  scoped2 = productRef('p2').of(c);
                }),
              ),
              Scope(
                create: [Product.new], // not productRef.create: matched by type
                child: _reader((c) => typed1 = c.of<Product>('p1')),
              ),
            ],
          ),
        ),
      ),
    );
    expect(global1, same(p1));
    expect(scoped1, same(p1));
    expect(typed1, same(p1));
    expect(global2.state, 'real p2');
    expect(scoped2.state, 'real p2');
    expect(scoped2, isNot(same(global2)));
    await tester.pumpWidget(_app(const SizedBox()));
    expect(p1.isDisposed, isFalse);
    expect(scoped2.isDisposed, isTrue);
  });

  testWidgets('without an override nothing changes', (tester) async {
    late Cart first;
    await tester.pumpWidget(_app(const Shop()));
    expect(find.text('Cart: 0'), findsOneWidget);
    expect((cartsMade, resultsMade), (1, 1));
    first = tester.element(find.text('Cart: 0')).of<Cart>();
    // An override that was mounted and removed leaves no trace.
    await tester.pumpWidget(
      _app(
        Scope.override(
          stores: [
            Cart(['x']),
          ],
          child: const SizedBox(),
        ),
      ),
    );
    expect(first.isDisposed, isTrue);
    await tester.pumpWidget(_app(const Shop()));
    expect(find.text('Cart: 0'), findsOneWidget);
    expect((cartsMade, resultsMade), (2, 2));
  });

  testWidgets('two stores of the read type are reported', (tester) async {
    await tester.pumpWidget(
      _app(
        Scope.override(
          stores: [Auth('a'), Auth('b')],
          child: Scope(create: [Auth.new], child: _reader((c) => c.of<Auth>())),
        ),
      ),
    );
    final error = tester.takeException();
    expect(error, isA<FlutterError>());
    expect('$error', contains('2 stores that are Auth'));
  });

  testWidgets('the exact type wins over a subtype', (tester) async {
    final auth = Auth('fake');
    late Auth seen;
    await tester.pumpWidget(
      _app(
        Scope.override(
          stores: [FakeAuth(), auth],
          child: Scope(
            create: [Auth.new],
            child: _reader((c) => seen = c.of()),
          ),
        ),
      ),
    );
    expect(seen, same(auth));
  });
}
