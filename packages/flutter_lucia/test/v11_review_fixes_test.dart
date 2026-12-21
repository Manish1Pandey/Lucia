// Review fixes (2026-12-19): reparenting out of a hidden TickerMode, the
// reads-nothing warning with InheritedWidget reads, web FileStorage
// clear, Scope dispose / eager-create cleanup, tagged-ref lookups,
// restore of stale data, and hot reload under a WatchStatefulWidget.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/no_storage.dart' as web;
import 'package:flutter_lucia/src/watch_widget.dart'
    show debugResetNoReadWarnings;
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

class _W extends WatchWidget {
  const _W(this.c, {super.key});
  final Cell<int> c;
  @override
  Widget build(BuildContext context) => Text('w${c.state}');
}

class _SW extends WatchStatefulWidget {
  const _SW(this.text, {super.key});
  final String Function() text;
  @override
  State<_SW> createState() => _SWState();
}

class _SWState extends State<_SW> {
  @override
  Widget build(BuildContext context) => Text(widget.text());
}

class _Tracked extends Store<int> {
  _Tracked(this.name, this.log) : super(0);
  final String name;
  final List<String> log;
  @override
  void dispose() {
    log.add(name);
    super.dispose();
  }
}

class _A extends _Tracked {
  _A(List<String> log) : super('a', log);
}

class _B extends _Tracked {
  _B(List<String> log) : super('b', log);
  @override
  void dispose() {
    super.dispose();
    throw StateError('b dispose');
  }
}

class _C extends _Tracked {
  _C(List<String> log) : super('c', log);
}

class _Boom extends Store<int> {
  _Boom() : super(0) {
    throw StateError('boom');
  }
}

class _Cart extends Store<int> {
  _Cart() : super(0);
}

class _Other extends Store<int> {
  _Other() : super(0);
}

var _stale = false;

class _Saved extends Store<int> with Restore<int> {
  _Saved() : super(0);
  void put(int v) => set(v);
  @override
  String get restoreKey => 'saved';
  @override
  Object? toRestorable(int state) => state;
  @override
  int fromRestorable(Object? data) =>
      _stale ? throw const FormatException('stale') : data! as int;
}

var _factor = 2;

void main() {
  group('reparent from a hidden TickerMode to a visible one', () {
    // Each builds the keyed widget [w] first under TickerMode(false), then
    // moves it (GlobalKey) to a plain parent.
    Future<void> move(WidgetTester t, Widget w) async {
      await t.pumpWidget(_app(TickerMode(enabled: false, child: w)));
      await t.pumpWidget(_app(Center(child: w)));
    }

    testWidgets('Watch rebuilds on a later change', (t) async {
      final c = Cell(0);
      await move(t, Watch((_) => Text('w${c.state}'), key: GlobalKey()));
      c.set(5);
      await t.pump();
      expect(find.text('w5'), findsOneWidget);
    });

    testWidgets('WatchWidget rebuilds on a later change', (t) async {
      final c = Cell(0);
      await move(t, _W(c, key: GlobalKey()));
      c.set(5);
      await t.pump();
      expect(find.text('w5'), findsOneWidget);
    });

    testWidgets('WatchStatefulWidget rebuilds on a later change', (t) async {
      final c = Cell(0);
      await move(t, _SW(() => 'w${c.state}', key: GlobalKey()));
      c.set(5);
      await t.pump();
      expect(find.text('w5'), findsOneWidget);
    });

    testWidgets('WatchWhen rebuilds on a later change', (t) async {
      final c = Cell(0);
      await move(
        t,
        WatchWhen<int>(
          key: GlobalKey(),
          select: (_) => c.state,
          when: (a, b) => true,
          builder: (_, v) => Text('w$v'),
        ),
      );
      c.set(5);
      await t.pump();
      expect(find.text('w5'), findsOneWidget);
    });

    testWidgets('WatchWidget catches up a change missed while hidden', (
      t,
    ) async {
      final c = Cell(0);
      final w = _W(c, key: GlobalKey());
      await t.pumpWidget(_app(TickerMode(enabled: false, child: w)));
      c.set(7);
      await t.pump();
      expect(find.text('w0'), findsOneWidget);
      await t.pumpWidget(_app(Center(child: w)));
      expect(find.text('w7'), findsOneWidget);
    });
  });

  group('reads-nothing warning', () {
    late MemorySink sink;
    late Logger previous;
    setUp(() {
      debugResetNoReadWarnings();
      sink = MemorySink();
      previous = Lucia.logger;
      Lucia.logger = Logger(level: LogLevel.warn, sinks: [sink]);
    });
    tearDown(() => Lucia.logger = previous);

    testWidgets('no warning when the build reads only an InheritedWidget', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          MediaQuery(
            data: const MediaQueryData(),
            child: Watch((c) => Text('${MediaQuery.of(c).size}')),
          ),
        ),
      );
      expect(sink.records, isEmpty);
    });
  });

  test('web FileStorage can clear', () {
    expect(<web.FileStorage>[], isA<List<ClearableStorage>>());
  });

  group('Scope cleanup', () {
    testWidgets('one throwing dispose still disposes the rest', (t) async {
      final log = <String>[];
      await t.pumpWidget(
        Scope(
          create: [() => _A(log), () => _B(log), () => _C(log)],
          child: Builder(
            builder: (c) {
              c.of<_A>();
              c.of<_B>();
              c.of<_C>();
              return const SizedBox();
            },
          ),
        ),
      );
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isStateError);
      expect(log, ['c', 'b', 'a']);
    });

    testWidgets('lazy: false disposes what it made when a factory throws', (
      t,
    ) async {
      final log = <String>[];
      await t.pumpWidget(
        Scope(
          lazy: false,
          create: [() => _A(log), _Boom.new],
          child: const SizedBox(),
        ),
      );
      expect(t.takeException(), isStateError);
      await t.pumpWidget(const SizedBox());
      expect(log, ['a']);
    });

    testWidgets('a tagged lookup of another type does not hide the entry', (
      t,
    ) async {
      addTearDown(StoreRef.resetAll);
      final cart = StoreRef(_Cart.new, tag: 'x');
      final other = StoreRef(_Other.new, tag: 'x');
      late BuildContext inner;
      await t.pumpWidget(
        Scope(
          create: [cart.create],
          child: Builder(
            builder: (c) {
              inner = c;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(identical(other.of(inner), other.instance), isTrue);
      expect(identical(cart.of(inner), cart.instance), isFalse);
    });
  });

  testWidgets('restoring stale data keeps the default and reports', (t) async {
    final observer = RecordingObserver();
    Lucia.observer = observer;
    addTearDown(() {
      Lucia.observer = null;
      _stale = false;
    });
    Widget app() => _app(
      RootRestorationScope(
        restorationId: 'root',
        child: Scope(
          create: [_Saved.new],
          child: RestoreStores(
            restorationId: 'r',
            stores: (c) => [c.of<_Saved>()],
            child: Watch((c) => Text('v${c.of<_Saved>().state}')),
          ),
        ),
      ),
    );
    await t.pumpWidget(app());
    t.element(find.byType(Watch)).of<_Saved>().put(3);
    await t.pump();
    _stale = true;
    await t.restartAndRestore();
    expect(t.takeException(), isNull);
    expect(find.text('v0'), findsOneWidget);
    expect(observer.errors.single.$2, isFormatException);
  });

  testWidgets('hot reload recomputes Derived under a WatchStatefulWidget', (
    t,
  ) async {
    final c = Cell(3);
    final d = Derived(() => c.state * _factor);
    await t.pumpWidget(_app(_SW(() => 'd${d.state}')));
    expect(find.text('d6'), findsOneWidget);
    _factor = 3;
    addTearDown(() => _factor = 2);
    unawaited(t.binding.reassembleApplication());
    await t.pump();
    expect(find.text('d9'), findsOneWidget);
  });
}
