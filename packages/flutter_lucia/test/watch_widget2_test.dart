// owned(), WatchWhen, Restore/RestoreStores and the reads-nothing warning.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/src/watch_widget.dart'
    show debugResetNoReadWarnings;
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

class _Db {
  _Db(this.log) {
    log.add('open');
  }
  final List<String> log;
  void close() => log.add('close');
}

class _CartStore extends Store<List<String>> with Restore<List<String>> {
  _CartStore() : super(const []);
  void add(String item) => set([...state, item]);
  @override
  String get restoreKey => 'cart';
  @override
  Object? toRestorable(List<String> state) => state;
  @override
  List<String> fromRestorable(Object? data) => [
    for (final item in data! as List) item as String,
  ];
}

class _Quiet extends WatchWidget {
  const _Quiet();
  @override
  Widget build(BuildContext context) => const Text('static');
}

void main() {
  group('owned', () {
    testWidgets('runs the disposer once, only if created', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(
        _app(
          Scope(
            create: [owned(() => _Db(log), (db) => db.close())],
            child: Builder(
              builder: (c) {
                c.of<_Db>();
                c.of<_Db>();
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(log, ['open']);
      await tester.pumpWidget(_app(const SizedBox()));
      expect(log, ['open', 'close']);
    });

    testWidgets('never created: never disposed; works with lazy: false', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(
        _app(
          Scope(
            create: [owned(() => _Db(log), (db) => db.close())],
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pumpWidget(_app(const SizedBox()));
      expect(log, isEmpty);
      await tester.pumpWidget(
        _app(
          Scope(
            lazy: false,
            create: [owned(() => _Db(log), (db) => db.close())],
            child: const SizedBox(),
          ),
        ),
      );
      expect(log, ['open']);
      await tester.pumpWidget(_app(const SizedBox()));
      expect(log, ['open', 'close']);
    });
  });

  group('WatchWhen', () {
    testWidgets('rebuilds only when `when` allows; builder gets the value', (
      tester,
    ) async {
      final n = Cell(0);
      var builds = 0;
      await tester.pumpWidget(
        _app(
          WatchWhen<int>(
            select: (_) => n.state,
            when: (previous, next) => next > previous,
            builder: (_, v) {
              builds++;
              return Text('v=$v');
            },
          ),
        ),
      );
      expect(builds, 1);
      n.set(5);
      await tester.pump();
      expect(builds, 2);
      expect(find.text('v=5'), findsOneWidget);
      n.set(3); // goes down: skipped
      await tester.pump();
      expect(builds, 2);
      expect(find.text('v=5'), findsOneWidget);
      n.set(4); // 3 -> 4 goes up
      await tester.pump();
      expect(builds, 3);
      expect(find.text('v=4'), findsOneWidget);
      n
        ..set(6)
        ..set(7);
      await tester.pump();
      expect(builds, 4, reason: 'several changes in a frame: one rebuild');
    });

    testWidgets('removed: stops listening', (tester) async {
      final n = Cell(0);
      await tester.pumpWidget(
        _app(
          WatchWhen<int>(
            select: (_) => n.state,
            when: (_, _) => true,
            builder: (_, v) => Text('$v'),
          ),
        ),
      );
      await tester.pumpWidget(_app(const SizedBox()));
      n.set(1);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('RestoreStores', () {
    testWidgets('state comes back after the OS restarts the app', (
      tester,
    ) async {
      Widget app() => _app(
        RootRestorationScope(
          restorationId: 'root',
          child: Scope(
            create: [_CartStore.new],
            child: RestoreStores(
              restorationId: 'shop',
              stores: (c) => [c.of<_CartStore>()],
              child: Watch((c) => Text('cart=${c.of<_CartStore>().state}')),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app());
      expect(find.text('cart=[]'), findsOneWidget);
      tester.element(find.byType(Watch)).of<_CartStore>().add('apple');
      await tester.pump();
      expect(find.text('cart=[apple]'), findsOneWidget);
      await tester.restartAndRestore();
      expect(find.text('cart=[apple]'), findsOneWidget);
    });
  });

  group('reads-nothing warning', () {
    late MemorySink sink;
    late Logger previous;
    List<String> warned() => [for (final r in sink.records) r.message];
    setUp(() {
      debugResetNoReadWarnings();
      sink = MemorySink();
      previous = Lucia.logger;
      Lucia.logger = Logger(level: LogLevel.warn, sinks: [sink]);
    });
    tearDown(() => Lucia.logger = previous);

    testWidgets('a Watch that reads nothing warns once per type', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Watch((_) => const Text('a')),
              Watch((_) => const Text('b')),
            ],
          ),
        ),
      );
      expect(warned().where((w) => w.contains('never update')), hasLength(1));
    });

    testWidgets('a WatchWidget that reads nothing warns', (tester) async {
      await tester.pumpWidget(_app(const _Quiet()));
      expect(
        warned().single,
        allOf(contains('_Quiet'), contains('never update')),
      );
    });

    testWidgets('no warning when it reads a store, a listenable or WatchWhen', (
      tester,
    ) async {
      final n = Cell(0);
      final v = ValueNotifier(0);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Watch((_) => Text('${n.state}')),
              Watch((c) => Text('${v.watch(c)}')),
              WatchWhen<int>(
                select: (_) => n.state,
                when: (a, b) => true,
                builder: (_, x) => const Text('w'),
              ),
            ],
          ),
        ),
      );
      expect(warned(), isEmpty);
    });

    testWidgets('no warning for a Scope.watch whose reads are in nested '
        'Watches', (tester) async {
      await tester.pumpWidget(
        _app(
          Scope.watch(
            () => Cell(0),
            (n) => Column(children: [Watch((_) => Text('n=${n.state}'))]),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('n=0'), findsOneWidget);
      expect(warned(), isEmpty);
    });

    testWidgets('a Scope.watch that reads nothing, with nothing tracked '
        'below, still warns', (tester) async {
      await tester.pumpWidget(
        _app(Scope.watch(() => Cell(0), (_) => const Text('static'))),
      );
      await tester.pump();
      expect(warned().where((w) => w.contains('never update')), hasLength(1));
    });
  });
}
