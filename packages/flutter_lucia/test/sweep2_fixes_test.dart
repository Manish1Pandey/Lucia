import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

class _BadDispose extends Store<int> {
  _BadDispose() : super(0);
  void inc() => set(state + 1);
  @override
  void dispose() {
    super.dispose();
    throw StateError('dispose failed');
  }
}

class _A extends Store<int> {
  _A() : super(0);
}

class _Boom extends Store<int> {
  _Boom() : super(0) {
    throw StateError('boom');
  }
}

Widget _host(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(800, 600)),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  group('runStoreTest when dispose throws', () {
    setUp(() {
      Lucia.observer = null;
      Lucia.storage = null;
    });

    test('puts the observer and storage back', () async {
      await expectLater(
        runStoreTest<_BadDispose>(
          build: _BadDispose.new,
          act: (s) => s.inc(),
          expect: [1],
        ),
        throwsStateError,
      );
      expect(Lucia.observer, isNull);
      expect(Lucia.storage, isNull);
    });

    test('keeps the failed check, not the dispose error', () async {
      await expectLater(
        runStoreTest<_BadDispose>(
          build: _BadDispose.new,
          act: (s) => s.inc(),
          expect: [99],
        ),
        throwsA(isA<TestFailure>()),
      );
      expect(Lucia.observer, isNull);
      expect(Lucia.storage, isNull);
    });
  });

  testWidgets('an eager Scope that fails to create detaches its link', (
    t,
  ) async {
    final link = ScopeLink();
    await t.pumpWidget(
      _host(
        Scope(
          link: link,
          lazy: false,
          create: [_A.new, _Boom.new],
          child: const SizedBox(),
        ),
      ),
    );
    expect(t.takeException(), isStateError);
    expect(link.isAttached, isFalse);
    await t.pumpWidget(const SizedBox());
    expect(link.isAttached, isFalse);
  });

  testWidgets('a paused LuciaLogView counts new lines once the buffer is '
      'full', (t) async {
    Lucia.resetServices();
    addTearDown(Lucia.resetServices);
    Lucia.logger = Logger(level: LogLevel.trace);
    final buffer = LuciaLogBuffer(limit: 3)..attach();
    addTearDown(buffer.dispose);
    await t.pumpWidget(_host(LuciaLogView(buffer: buffer)));
    Lucia.logger
      ..i('a')
      ..i('b')
      ..i('c');
    await t.pump();
    await t.pump();
    await t.tap(find.byKey(const ValueKey('lucia-log-Pause')));
    await t.pump();
    Lucia.logger
      ..i('d')
      ..i('e');
    await t.pump();
    await t.pump();
    expect(find.byKey(const ValueKey('lucia-log-Resume +2')), findsOneWidget);
  });
}
