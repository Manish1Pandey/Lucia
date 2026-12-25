// Regression tests for the 2026-12 bug sweep.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class Counted extends Store<int> with Restore<int> {
  Counted() : super(0);
  final ls = <Function>[];
  @override
  void addListener(void Function() l) {
    ls.add(l);
    super.addListener(l);
  }

  @override
  void removeListener(void Function() l) {
    ls.remove(l);
    super.removeListener(l);
  }

  @override
  String get restoreKey => 'c';
  @override
  Object? toRestorable(int s) => s;
  @override
  int fromRestorable(Object? d) => d! as int;
}

class Api {
  Api([this.name = 'real']);
  final String name;
}

class Cart {}

Widget ltr(Widget c) =>
    Directionality(textDirection: TextDirection.ltr, child: c);

void main() {
  testWidgets('RestoreStores removes its store listener on unmount', (t) async {
    final store = Counted();
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    await t.pumpWidget(
      WidgetsApp(
        restorationScopeId: 'app',
        color: const Color(0xFF000000),
        builder: (c, _) => ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (c, on, _) => on
              ? RestoreStores(
                  restorationId: 'r',
                  stores: (_) => [store],
                  child: const SizedBox(),
                )
              : const SizedBox(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(store.ls, hasLength(1));
    for (var i = 0; i < 3; i++) {
      show.value = false;
      await t.pump();
      show.value = true;
      await t.pump();
    }
    show.value = false;
    await t.pump();
    expect(store.ls, isEmpty);
  });

  testWidgets('a Scope rebuilt with a new ScopeLink attaches it', (t) async {
    final a = ScopeLink();
    final b = ScopeLink();
    Cart? seen;
    Widget tree(ScopeLink l, {bool linked = false}) => ltr(
      Column(
        children: [
          Scope(link: l, create: [Cart.new], child: const SizedBox()),
          if (linked)
            Scope.linked(
              link: l,
              child: Builder(
                builder: (c) {
                  seen = c.of<Cart>();
                  return const SizedBox();
                },
              ),
            ),
        ],
      ),
    );
    await t.pumpWidget(tree(a));
    expect(a.isAttached, isTrue);
    await t.pumpWidget(tree(b, linked: true));
    expect(t.takeException(), isNull);
    expect([b.isAttached, a.isAttached], [true, false]);
    expect(seen, isA<Cart>());
    await t.pumpWidget(ltr(const SizedBox()));
    expect([b.isAttached, a.isAttached], [false, false]);
  });

  testWidgets('after swaps the other way, plain Scopes create eagerly', (
    t,
  ) async {
    await t.pumpWidget(
      ltr(Scope.override(stores: [Api('fake')], child: const SizedBox())),
    );
    await t.pumpWidget(ltr(const Scope(create: [], child: SizedBox())));
    await t.pumpWidget(ltr(const SizedBox()));
    var made = 0;
    await t.pumpWidget(
      ltr(
        Scope(
          lazy: false,
          create: [
            () {
              made++;
              return Api();
            },
          ],
          child: const SizedBox(),
        ),
      ),
    );
    expect(made, 1);
  });

  testWidgets('swapping Scope to Scope.override keeps the counter right', (
    t,
  ) async {
    await t.pumpWidget(ltr(const Scope(create: [], child: SizedBox())));
    await t.pumpWidget(
      ltr(Scope.override(stores: [Api('fake')], child: const SizedBox())),
    );
    await t.pumpWidget(ltr(const Scope(create: [], child: SizedBox())));
    await t.pumpWidget(
      ltr(Scope.override(stores: [Api('fake')], child: const SizedBox())),
    );
    await t.pumpWidget(ltr(const SizedBox()));
    // With the counter off by one, eager creation would be skipped.
    var made = 0;
    await t.pumpWidget(
      ltr(
        Scope(
          lazy: false,
          create: [
            () {
              made++;
              return Api();
            },
          ],
          child: const SizedBox(),
        ),
      ),
    );
    expect(made, 1);
    await t.pumpWidget(ltr(const SizedBox()));
  });

  testWidgets('a later Scope.override still applies', (t) async {
    String? seen;
    await t.pumpWidget(
      ltr(
        Scope.override(
          stores: [Api('fake')],
          child: Scope(
            create: [Api.new],
            child: Builder(
              builder: (c) {
                seen = c.of<Api>().name;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    expect(seen, 'fake');
    await t.pumpWidget(ltr(const SizedBox()));
  });

  testWidgets('StoreRef.of under a dead link and a nested Scope falls back', (
    t,
  ) async {
    final ref = StoreRef(Cart.new);
    final dead = ScopeLink();
    Object? got;
    await t.pumpWidget(
      ltr(
        Scope.linked(
          link: dead,
          child: Scope(
            create: [Api.new],
            child: Builder(
              builder: (c) {
                got = ref.of(c);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(got, isA<Cart>());
  });
}
