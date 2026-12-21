// Tests change some stores directly to check the store itself.
// ignore_for_file: invalid_use_of_protected_member

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

import 'support.dart';

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

class AuthStore extends Store<String?> {
  AuthStore() : super(null);
  void login(String user) => set(user);
  void logout() => set(null);
}

class CartStore extends Store<List<String>> {
  CartStore(this.auth) : super(const []);
  final AuthStore auth;
}

class _A {
  _A() : b = Scope.read<_B>();
  final _B b;
}

class _B {
  _B() : a = Scope.read<_A>();
  final _A a;
}

void main() {
  group('FR-08 scope', () {
    testWidgets('creates lazily and disposes exactly once', (tester) async {
      var created = 0;
      late CounterStore store;
      final show = ValueNotifier(true);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: show,
            builder: (_, visible, _) => visible
                ? Scope(
                    create: [
                      () {
                        created++;
                        return store = CounterStore();
                      },
                    ],
                    child: Builder(
                      builder: (context) {
                        return GestureDetector(
                          onTap: () => context.of<CounterStore>().increment(),
                          child: const Text('tap'),
                        );
                      },
                    ),
                  )
                : const SizedBox(),
          ),
        ),
      );
      expect(created, 0); // nothing read yet
      await tester.tap(find.text('tap'));
      await tester.tap(find.text('tap'));
      expect(created, 1);
      expect(store.state, 2);
      show.value = false;
      await tester.pump();
      expect(store.disposed, 1);
      expect(store.isDisposed, isTrue);
    });

    testWidgets('missing store gives a clear error', (tester) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              context.of<CounterStore>();
              return const SizedBox();
            },
          ),
        ),
      );
      final error = tester.takeException();
      expect(
        error.toString(),
        contains('no Scope above this widget provides CounterStore'),
      );
    });
  });

  group('FR-09 watch', () {
    testWidgets('rebuilds for the store it read, not for others', (
      tester,
    ) async {
      final a = CounterStore();
      final b = CounterStore();
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Watch((_) {
            builds++;
            return Text('${a.state}');
          }),
        ),
      );
      expect(builds, 1);
      b.increment();
      await tester.pump();
      expect(builds, 1);
      a.increment();
      await tester.pump();
      expect(builds, 2);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('dependencies follow what the last build read', (tester) async {
      final useA = CounterStore(1);
      final a = CounterStore();
      final b = CounterStore();
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Watch((_) {
            builds++;
            return Text('${useA.state == 1 ? a.state : b.state}');
          }),
        ),
      );
      useA.set(0);
      await tester.pump();
      expect(builds, 2);
      a.increment(); // no longer read
      await tester.pump();
      expect(builds, 2);
      b.increment();
      await tester.pump();
      expect(builds, 3);
    });

    testWidgets('reads through context.of inside a scope', (tester) async {
      await tester.pumpWidget(
        _app(
          Scope(
            create: [CounterStore.new],
            child: Watch(
              (context) => GestureDetector(
                onTap: context.of<CounterStore>().increment,
                child: Text('${context.of<CounterStore>().state}'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('0'));
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('unsubscribes when removed', (tester) async {
      final a = CounterStore();
      var notified = 0;
      a.addListener(() => notified++);
      await tester.pumpWidget(_app(Watch((_) => Text('${a.state}'))));
      await tester.pumpWidget(_app(const SizedBox()));
      a.increment();
      await tester.pump();
      expect(notified, 1); // only our own listener remains
      expect(tester.takeException(), isNull);
    });

    testWidgets('a change during a build is applied after the frame', (
      tester,
    ) async {
      final a = CounterStore();
      final trigger = CounterStore();
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Watch((_) {
                builds++;
                return Text('a=${a.state}');
              }),
              Watch((_) {
                if (trigger.state == 1) a.increment(); // mutates during build
                return const SizedBox();
              }),
            ],
          ),
        ),
      );
      trigger.increment();
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(find.text('a=1'), findsOneWidget);
      expect(builds, 2);
    });
  });

  group('FR-10 select', () {
    testWidgets('rebuilds only when the selected field changes', (
      tester,
    ) async {
      final profile = ProfileStore();
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Watch((_) {
            builds++;
            return Text(profile.select((p) => p.name));
          }),
        ),
      );
      profile.birthday();
      await tester.pump();
      expect(builds, 1);
      profile.rename('Bo');
      await tester.pump();
      expect(builds, 2);
      expect(find.text('Bo'), findsOneWidget);
    });
  });

  group('FR-11 react', () {
    testWidgets('runs once per matching change, not initially, no rebuild', (
      tester,
    ) async {
      final auth = AuthStore()..login('ana');
      final calls = <String?>[];
      var childBuilds = 0;
      await tester.pumpWidget(
        _app(
          React<String?>(
            watch: (_) => auth.state,
            when: (was, now) => now == null, // only on logout
            then: (_, user) => calls.add(user ?? 'logged out'),
            child: Builder(
              builder: (_) {
                childBuilds++;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(calls, isEmpty);
      auth.logout();
      auth.login('bo');
      auth.logout();
      await tester.pump();
      expect(calls, ['logged out', 'logged out']);
      expect(childBuilds, 1);
    });

    testWidgets('never runs during a build', (tester) async {
      final a = CounterStore();
      final trigger = CounterStore();
      final phases = <SchedulerPhase>[];
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              React<int>(
                watch: (_) => a.state,
                then: (_, _) =>
                    phases.add(SchedulerBinding.instance.schedulerPhase),
                child: const SizedBox(),
              ),
              Watch((_) {
                if (trigger.state == 1) a.increment();
                return const SizedBox();
              }),
            ],
          ),
        ),
      );
      trigger.increment();
      await tester.pump();
      expect(phases, hasLength(1));
      expect(phases.single, isNot(SchedulerPhase.persistentCallbacks));
    });

    testWidgets('stops after removal', (tester) async {
      final a = CounterStore();
      var calls = 0;
      await tester.pumpWidget(
        _app(
          React<int>(
            watch: (_) => a.state,
            then: (_, _) => calls++,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pumpWidget(_app(const SizedBox()));
      a.increment();
      expect(calls, 0);
    });
  });

  group('FR-13 store-to-store', () {
    testWidgets('a store receives another from the same and a parent scope', (
      tester,
    ) async {
      late CartStore cart;
      late CartStore nestedCart;
      await tester.pumpWidget(
        _app(
          Scope(
            create: [
              () => CartStore(Scope.read()), // declared before its dependency
              AuthStore.new,
            ],
            child: Builder(
              builder: (outer) {
                cart = outer.of<CartStore>();
                return Scope(
                  create: [() => CartStore(Scope.read())],
                  child: Builder(
                    builder: (inner) {
                      nestedCart = inner.of<CartStore>();
                      return const SizedBox();
                    },
                  ),
                );
              },
            ),
          ),
        ),
      );
      expect(identical(nestedCart.auth, cart.auth), isTrue);
      expect(identical(nestedCart, cart), isFalse);
    });

    testWidgets('a factory asking for a missing store gets a clear error', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Scope(
            create: [() => CartStore(Scope.read())],
            child: Builder(
              builder: (context) {
                context.of<CartStore>();
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(
        tester.takeException().toString(),
        contains('no Scope above this widget provides AuthStore'),
      );
    });

    testWidgets('circular dependency is reported', (tester) async {
      await tester.pumpWidget(
        _app(
          Scope(
            create: [_A.new, _B.new],
            child: Builder(
              builder: (context) {
                context.of<_A>();
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(
        tester.takeException().toString(),
        contains('circular dependency'),
      );
    });

    testWidgets('disposes in reverse creation order', (tester) async {
      final order = <String>[];
      await tester.pumpWidget(
        _app(
          Scope(
            create: [
              () => _Logged('cart', order, Scope.read()),
              () => _LoggedAuth(order),
            ],
            child: Builder(
              builder: (context) {
                context.of<_Logged>();
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await tester.pumpWidget(_app(const SizedBox()));
      expect(order, ['cart', 'auth']);
    });
  });

  group('NFR-03 hello world', () {
    testWidgets('counter in under 10 lines works', (tester) async {
      await tester.pumpWidget(
        _app(
          Scope(
            create: [CounterStore.new],
            child: Watch(
              (c) => GestureDetector(
                onTap: c.of<CounterStore>().increment,
                child: Text('${c.of<CounterStore>().state}'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('0'));
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
    });
  });
}

class _LoggedAuth extends Store<int> {
  _LoggedAuth(this.order) : super(0);
  final List<String> order;
  @override
  void dispose() {
    order.add('auth');
    super.dispose();
  }
}

class _Logged extends Store<int> {
  _Logged(this.name, this.order, this.auth) : super(0);
  final String name;
  final List<String> order;
  final _LoggedAuth auth;
  @override
  void dispose() {
    order.add(name);
    super.dispose();
  }
}
