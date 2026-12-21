// v0.6: ScopeLink (used by lucia_router for FR-59 screen stores).
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class Api {}

class Cart implements Disposable {
  Cart(this.api);
  final Api api;
  static int disposed = 0;
  @override
  void dispose() => disposed++;
}

Widget ltr(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

void main() {
  testWidgets('a linked subtree reads the scope and its ancestors', (
    tester,
  ) async {
    final link = ScopeLink();
    Cart.disposed = 0;
    Cart? seen;
    Api? seenApi;
    Widget tree({required bool owner, required bool linked}) => ltr(
      Scope(
        create: [Api.new],
        child: Column(
          children: [
            if (owner)
              Scope(
                link: link,
                create: [() => Cart(Scope.read())],
                child: const SizedBox(),
              ),
            if (linked)
              Scope.linked(
                link: link,
                child: Builder(
                  builder: (context) {
                    seen = context.of<Cart>();
                    seenApi = context.of<Api>();
                    return const SizedBox();
                  },
                ),
              ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(tree(owner: true, linked: true));
    expect(link.isAttached, isTrue);
    expect(seen, isNotNull);
    expect(seen!.api, same(seenApi));

    // The owner disposes; the link lets go.
    await tester.pumpWidget(tree(owner: false, linked: false));
    expect(Cart.disposed, 1);
    expect(link.isAttached, isFalse);
  });

  testWidgets('reading through a dead link says so', (tester) async {
    final link = ScopeLink();
    await tester.pumpWidget(
      ltr(
        Scope.linked(
          link: link,
          child: Builder(
            builder: (context) {
              context.of<Cart>();
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(
      tester.takeException().toString(),
      contains('the Scope this widget is linked to is not alive'),
    );
  });
}
