// WatchWidget, WatchStatefulWidget, Listenable.watch, Watch.child,
// Scope(lazy: false), CellsState, WatchPaint and LuciaScreen: each must
// rebuild exactly as often as Watch does.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

int _watchWidgetBuilds = 0;

class _Total extends WatchWidget {
  const _Total(this.cell);
  final Cell<int> cell;
  @override
  Widget build(BuildContext context) {
    _watchWidgetBuilds++;
    return Text('n=${cell.state}');
  }
}

int _statefulBuilds = 0;

class _Counter extends WatchStatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> with CellsState {
  late final count = cell(0, label: 'local');
  late final items = listCell<String>(['a']);
  @override
  Widget build(BuildContext context) {
    _statefulBuilds++;
    return GestureDetector(
      onTap: () => count.set(count.state + 1),
      child: Text('c=${count.state} i=${items.state.length}'),
    );
  }
}

void main() {
  group('WatchWidget', () {
    testWidgets('rebuilds like Watch: once per change, only the reader', (
      tester,
    ) async {
      final n = Cell(0);
      final other = Cell(0);
      _watchWidgetBuilds = 0;
      var watchBuilds = 0;
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              _Total(n),
              Watch((_) {
                watchBuilds++;
                return Text('n=${n.state}');
              }),
            ],
          ),
        ),
      );
      expect(_watchWidgetBuilds, 1);
      other.set(5); // not read: no rebuild
      n
        ..set(1)
        ..set(2);
      await tester.pump();
      expect(_watchWidgetBuilds, 2);
      expect(watchBuilds, _watchWidgetBuilds);
      expect(find.text('n=2'), findsNWidgets(2));
    });

    testWidgets('adds no element beyond its own', (tester) async {
      final n = Cell(0);
      await tester.pumpWidget(_app(_Total(n)));
      final element = tester.element(find.byType(_Total));
      expect(element, isA<StatelessElement>());
      // Directionality > _Total > Text > RichText: nothing in between.
      var depth = 0;
      element.visitChildren((_) => depth++);
      expect(depth, 1);
    });

    testWidgets('hidden (TickerMode off) skips rebuilds, catches up once', (
      tester,
    ) async {
      final n = Cell(0);
      _watchWidgetBuilds = 0;
      Widget app(bool on) => _app(TickerMode(enabled: on, child: _Total(n)));
      await tester.pumpWidget(app(false));
      n
        ..set(1)
        ..set(2);
      await tester.pump();
      expect(_watchWidgetBuilds, 1);
      await tester.pumpWidget(app(true));
      expect(find.text('n=2'), findsOneWidget);
      expect(_watchWidgetBuilds, 2);
    });

    testWidgets('stops listening when removed', (tester) async {
      final n = Cell(0);
      await tester.pumpWidget(_app(_Total(n)));
      await tester.pumpWidget(_app(const SizedBox()));
      n.set(3);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new widget instance rebuilds and keeps tracking', (
      tester,
    ) async {
      final a = Cell(1);
      final b = Cell(10);
      await tester.pumpWidget(_app(_Total(a)));
      await tester.pumpWidget(_app(_Total(b)));
      expect(find.text('n=10'), findsOneWidget);
      a.set(2); // no longer read
      await tester.pump();
      expect(find.text('n=10'), findsOneWidget);
      b.set(11);
      await tester.pump();
      expect(find.text('n=11'), findsOneWidget);
    });
  });

  group('WatchStatefulWidget + CellsState', () {
    testWidgets('build is tracked; cells are disposed with the State', (
      tester,
    ) async {
      _statefulBuilds = 0;
      await tester.pumpWidget(_app(const _Counter()));
      expect(find.text('c=0 i=1'), findsOneWidget);
      await tester.tap(find.byType(GestureDetector));
      await tester.pump();
      expect(_statefulBuilds, 2);
      expect(find.text('c=1 i=1'), findsOneWidget);
      final state = tester.state<_CounterState>(find.byType(_Counter));
      final count = state.count;
      final items = state.items;
      await tester.pumpWidget(_app(const SizedBox()));
      expect(count.isDisposed, isTrue);
      expect(items.isDisposed, isTrue);
    });
  });

  group('Listenable.watch', () {
    testWidgets('Watch rebuilds on a ChangeNotifier and a ValueNotifier', (
      tester,
    ) async {
      final notifier = ChangeNotifier();
      final value = ValueNotifier(0);
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Watch((context) {
            builds++;
            notifier.watch(context);
            return Text('v=${value.watch(context)}');
          }),
        ),
      );
      expect(builds, 1);
      value.value = 1;
      await tester.pump();
      expect(builds, 2);
      expect(find.text('v=1'), findsOneWidget);
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      notifier.notifyListeners();
      await tester.pump();
      expect(builds, 3);
    });

    testWidgets('works in a WatchWidget with a ScrollController', (
      tester,
    ) async {
      final scroll = ScrollController();
      var builds = 0;
      await tester.pumpWidget(
        _app(
          SizedBox(
            height: 100,
            child: Column(
              children: [
                _OffsetText(scroll, () => builds++),
                Expanded(
                  child: ListView(
                    controller: scroll,
                    children: const [SizedBox(height: 1000)],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(builds, 1);
      scroll.jumpTo(40);
      await tester.pump();
      expect(find.text('off=40'), findsOneWidget);
      expect(builds, 2);
      scroll.dispose();
    });

    testWidgets('stops listening when the build no longer asks', (
      tester,
    ) async {
      final a = ValueNotifier(0);
      final use = Cell(true);
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Watch((context) {
            builds++;
            return Text('${use.state ? a.watch(context) : -1}');
          }),
        ),
      );
      use.set(false);
      await tester.pump();
      expect(builds, 2);
      a.value = 5;
      await tester.pump();
      expect(builds, 2, reason: 'a is no longer watched');
      use.set(true);
      await tester.pump();
      a.value = 6;
      await tester.pump();
      expect(builds, 4);
    });

    testWidgets('removing the widget removes its listener', (tester) async {
      final a = ValueNotifier(0);
      await tester.pumpWidget(_app(Watch((c) => Text('${a.watch(c)}'))));
      await tester.pumpWidget(_app(const SizedBox()));
      a.value = 1; // would throw "setState after dispose" if still attached
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('outside a build it says what to do', (tester) async {
      await tester.pumpWidget(_app(Builder(builder: (c) => const SizedBox())));
      final context = tester.element(find.byType(SizedBox));
      expect(
        () => ValueNotifier(0).watch(context),
        throwsA(
          isA<FlutterError>().having(
            (e) => e.message,
            'message',
            contains('addListener'),
          ),
        ),
      );
    });
  });

  group('Watch.child', () {
    testWidgets('the child is built once; the builder runs per change', (
      tester,
    ) async {
      final n = Cell(0);
      var childBuilds = 0;
      var builderRuns = 0;
      final heavy = _Probe(() => childBuilds++);
      await tester.pumpWidget(
        _app(
          Watch.child((context, child) {
            builderRuns++;
            return Column(children: [Text('${n.state}'), child!]);
          }, child: heavy),
        ),
      );
      n.set(1);
      await tester.pump();
      n.set(2);
      await tester.pump();
      expect(builderRuns, 3);
      expect(childBuilds, 1);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('a new child from the parent is used', (tester) async {
      final n = Cell(0);
      Widget app(String label) => _app(
        Watch.child(
          (context, child) => Column(children: [Text('${n.state}'), child!]),
          child: Text(label),
        ),
      );
      await tester.pumpWidget(app('x'));
      await tester.pumpWidget(app('y'));
      expect(find.text('y'), findsOneWidget);
    });
  });

  group('Scope(lazy: false)', () {
    testWidgets('creates every store at mount, in order', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(
        _app(
          Scope(
            lazy: false,
            create: [() => _Logged('a', log), () => _Logged2('b', log)],
            child: const SizedBox(),
          ),
        ),
      );
      expect(log, ['a', 'b']);
      await tester.pumpWidget(_app(const SizedBox()));
      expect(log, ['a', 'b', 'dispose b', 'dispose a']);
    });

    testWidgets('the default stays lazy', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(
        _app(
          Scope(
            create: [() => _Logged('a', log)],
            child: Builder(builder: (c) => const SizedBox()),
          ),
        ),
      );
      expect(log, isEmpty);
    });

    testWidgets('a read gets the eagerly made instance', (tester) async {
      final log = <String>[];
      late _Logged read;
      await tester.pumpWidget(
        _app(
          Scope(
            lazy: false,
            create: [() => _Logged('a', log)],
            child: Builder(
              builder: (c) {
                read = c.of<_Logged>();
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(log, ['a']);
      expect(read.name, 'a');
    });
  });

  group('WatchPaint', () {
    testWidgets('repaints on a store change without rebuilding', (
      tester,
    ) async {
      final level = Cell(1.0);
      var paints = 0;
      var parentBuilds = 0;
      final seen = <double>[];
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (c) {
              parentBuilds++;
              return WatchPaint(
                size: const Size(10, 10),
                paint: (canvas, size) {
                  paints++;
                  seen.add(level.state);
                },
              );
            },
          ),
        ),
      );
      expect(paints, 1);
      level.set(2);
      await tester.pump();
      expect(paints, 2);
      expect(seen, [1.0, 2.0]);
      expect(parentBuilds, 1);
    });
  });

  group('LuciaScreen', () {
    testWidgets('size follows the window, no context needed', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      var builds = 0;
      await tester.pumpWidget(
        _app(
          Watch((_) {
            builds++;
            // toStringAsFixed: on the JS web compilers 400.0 prints as "400".
            return Text(LuciaScreen.size.state.width.toStringAsFixed(1));
          }),
        ),
      );
      expect(find.text('400.0'), findsOneWidget);
      tester.view.physicalSize = const Size(1000, 600);
      await tester.pump();
      expect(find.text('500.0'), findsOneWidget);
      expect(builds, 2);
      expect(LuciaScreen.pixelRatio.state, 2);
    });
  });
}

class _OffsetText extends WatchWidget {
  const _OffsetText(this.controller, this.onBuild);
  final ScrollController controller;
  final VoidCallback onBuild;
  @override
  Widget build(BuildContext context) {
    onBuild();
    controller.watch(context);
    final off = controller.hasClients ? controller.offset : 0.0;
    return Text('off=${off.round()}');
  }
}

class _Probe extends StatelessWidget {
  const _Probe(this.onBuild);
  final VoidCallback onBuild;
  @override
  Widget build(BuildContext context) {
    onBuild();
    return const Text('heavy');
  }
}

class _Logged extends Store<int> {
  _Logged(this.name, this.log) : super(0) {
    log.add(name);
  }
  final String name;
  final List<String> log;
  @override
  void dispose() {
    log.add('dispose $name');
    super.dispose();
  }
}

class _Logged2 extends _Logged {
  _Logged2(super.name, super.log);
}
