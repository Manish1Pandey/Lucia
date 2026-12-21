// Plain-words messages for common beginner mistakes in widgets (debug
// builds only): a store read in build without Watch, a store changed
// inside build, and a Scope built beside (not above) the code that reads
// it. Each message is checked word for word, and each legitimate pattern
// is checked to stay silent.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/src/debug_checks.dart';
import 'package:flutter_test/flutter_test.dart';

/// The warnings come from reading the call stack, which only the VM's
/// stack format allows; on the web the checks stay silent by design
/// (debug_checks.dart), so the tests that expect a warning are VM-only.
/// The tests that expect silence run everywhere.
const _webStack = kIsWeb;

class Counter extends Store<int> {
  Counter([super.initial = 0]);
  void increment() => set(state + 1);
}

/// Reads [Counter] in its constructor: a one-off read while a Scope
/// creates it.
class Doubled extends Store<int> {
  Doubled(Counter counter) : super(counter.state * 2);
}

class Loader extends AsyncStore<int> {
  @override
  void onReady() => load(() async => 1);
}

/// A widget that listens by hand and reads the store untracked on purpose.
class ByHand extends StatefulWidget {
  const ByHand(this.counter, {super.key});
  final Counter counter;
  @override
  State<ByHand> createState() => _ByHandState();
}

class _ByHandState extends State<ByHand> {
  void _changed() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.counter.addListener(_changed);
  }

  @override
  void dispose() {
    widget.counter.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text('${widget.counter.state}');
}

/// Reads and changes the store in initState and didChangeDependencies.
class InitReader extends StatefulWidget {
  const InitReader(this.cell, {super.key});
  final Cell<int> cell;
  @override
  State<InitReader> createState() => _InitReaderState();
}

class _InitReaderState extends State<InitReader> {
  late int first;

  @override
  void initState() {
    super.initState();
    first = widget.cell.value;
    widget.cell.set(first + 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.cell.value;
  }

  @override
  Widget build(BuildContext context) => Text('$first');
}

class Bare extends StatelessWidget {
  const Bare(this.cell, {super.key});
  final Cell<int> cell;
  @override
  Widget build(BuildContext context) => Text('${cell.value}');
}

class SetsInBuild extends StatelessWidget {
  const SetsInBuild(this.cell, {super.key});
  final Cell<int> cell;
  @override
  Widget build(BuildContext context) {
    cell.set(5);
    return const SizedBox();
  }
}

Widget app(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Scope(create: const [], child: child),
);

void main() {
  late MemorySink sink;

  List<String> warnings(String text) => [
    for (final r in sink.records)
      if (r.message.contains(text)) r.message,
  ];

  const notWatched = 'but not inside Watch';
  const inBuild = 'while the screen was being built';

  setUp(() {
    sink = MemorySink();
    Lucia.logger = Logger(level: LogLevel.warn, sinks: [sink]);
    debugResetLuciaChecks();
  });

  group('read in build without Watch', () {
    testWidgets('a Cell: says what happens and how to fix it', (tester) async {
      final cell = Cell(0);
      await tester.pumpWidget(app(Bare(cell)));
      expect(warnings(notWatched), [
        'Lucia: Cell<int> was read while building a widget, but not inside '
            'Watch, so this screen will not update when Cell<int> changes. '
            "Wrap the part that shows it: Watch((context) => "
            "Text('\${cell.value}')). If you meant to read it only once, use "
            'cell.peek instead.',
      ]);
    }, skip: _webStack);

    testWidgets('a store from context.of, with its label, once per type', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Scope(
            create: [Counter.new],
            child: Builder(
              builder: (context) => Column(
                children: [
                  for (var i = 0; i < 3; i++) _ReadsCounter(key: ValueKey(i)),
                ],
              ),
            ),
          ),
        ),
      );
      final found = warnings(notWatched);
      expect(found, hasLength(1));
      expect(found.single, startsWith('Lucia: Counter was read while'));
      expect(found.single, contains("Text('\${store.state}')"));
      expect(found.single, contains('use store.peek instead'));
    }, skip: _webStack);

    testWidgets('an untracked select warns too', (tester) async {
      final cell = Cell(0);
      await tester.pumpWidget(
        app(Builder(builder: (_) => Text('${cell.select((v) => v.isEven)}'))),
      );
      expect(
        warnings(notWatched).single,
        startsWith('Lucia: Cell<int> was read while building'),
      );
    }, skip: _webStack);

    testWidgets('a label is shown', (tester) async {
      await tester.pumpWidget(app(Bare(Cell(0, label: 'clicks'))));
      expect(
        warnings(notWatched).single,
        startsWith("Lucia: Cell<int> 'clicks' was read while building"),
      );
    }, skip: _webStack);

    testWidgets('no warning for legitimate reads', (tester) async {
      final cell = Cell(1);
      final other = Cell(2);
      final doubledSource = Derived(() => cell.value * 2);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Scope(
            create: [Counter.new, () => Doubled(Scope.read())],
            child: Column(
              children: [
                // Inside Watch, also a Derived and a select.
                Watch((context) => Text('${cell.value}')),
                Watch((context) => Text('${doubledSource.state}')),
                Watch((context) => Text('${other.select((v) => v.isEven)}')),
                // Scope.watch, and a store whose constructor reads another.
                Scope.watch(() => Cell(3), (c) => Text('${c.value}')),
                Builder(
                  builder: (context) =>
                      Watch((_) => Text('${context.of<Doubled>().state}')),
                ),
                // peek, on purpose.
                Builder(builder: (context) => Text('${cell.peek}')),
                // React reads tracked.
                React<int>(
                  watch: (context) => other.value,
                  then: (_, _) {},
                  child: const SizedBox(),
                ),
                // initState / didChangeDependencies.
                InitReader(Cell(7)),
                // A ValueListenableBuilder rebuilds by itself.
                ValueListenableBuilder<int>(
                  valueListenable: other.listenable,
                  builder: (context, value, _) => Text('${other.value}'),
                ),
                // A widget that listens by hand.
                ByHand(Counter()),
                // A tap reads in a callback.
                GestureDetector(
                  onTap: () => cell.value,
                  child: const Text('tap'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('tap'));
      cell.set(4);
      await tester.pump();
      // Reads in the test body, outside any build.
      expect(cell.value, 4);
      expect(sink.records, isEmpty);
    });
  });

  group('changed in build', () {
    testWidgets('in a build method: says where to change it instead', (
      tester,
    ) async {
      final cell = Cell(0);
      await tester.pumpWidget(app(SetsInBuild(cell)));
      expect(warnings(inBuild), [
        'Lucia: Cell<int> was changed while the screen was being built. '
            'Change it in a button press (onTap, onPressed) or in initState, '
            'not inside build.',
      ]);
    }, skip: _webStack);

    testWidgets('in a Watch builder', (tester) async {
      final cell = Cell(0, label: 'x');
      await tester.pumpWidget(
        app(
          Watch((context) {
            cell.set(1);
            return const SizedBox();
          }),
        ),
      );
      expect(
        warnings(inBuild).single,
        startsWith("Lucia: Cell<int> 'x' was changed while the screen"),
      );
    }, skip: _webStack);

    testWidgets('no warning for changes in initState, taps, after the '
        'frame, or a store loading in onReady', (tester) async {
      final cell = Cell(0);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Scope(
            create: [Loader.new],
            child: Column(
              children: [
                InitReader(Cell(1)),
                Builder(
                  builder: (context) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => cell.set(9),
                    );
                    return Watch(
                      (_) => Text('${context.of<Loader>().state.data}'),
                    );
                  },
                ),
                GestureDetector(
                  onTap: () => cell.set(cell.peek + 1),
                  child: const Text('tap'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('tap'));
      await tester.pump();
      expect(cell.peek, 10);
      expect(find.text('1'), findsWidgets);
      expect(sink.records, isEmpty);
    });
  });

  group('Scope built beside the code that reads it', () {
    const beside =
        'A Scope that provides Counter is below this widget, not above it';

    testWidgets('a callback using the outer context explains the fix', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) => Scope(
              create: [Counter.new],
              child: GestureDetector(
                onTap: () => context.of<Counter>().increment(),
                child: const Text('tap'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('tap'));
      final error = tester.takeException();
      expect(error, isA<FlutterError>());
      expect(
        '$error',
        'Lucia: no Scope above this widget provides Counter.\n'
            'A Scope that provides Counter is below this widget, not above '
            'it: most likely the Scope is built in this same widget\'s build '
            'method. That build, and callbacks written in it such as '
            'onPressed, use this widget\'s context, which is beside the '
            'Scope, not below it.\n'
            'Move the code that reads Counter into a child widget or a '
            'Builder, or use Scope.watch(Counter.new, (value) => ...).',
      );
    });

    testWidgets('no Scope anywhere: the plain message only', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) => GestureDetector(
              onTap: () => context.of<Counter>(),
              child: const Text('tap'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('tap'));
      final error = '${tester.takeException()}';
      expect(
        error,
        'Lucia: no Scope above this widget provides Counter.\n'
        'Add Scope(create: [Counter.new], child: ...) above it.',
      );
      expect(error, isNot(contains(beside)));
    });

    testWidgets('a Scope for another type below: the plain message only', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) => Scope(
              create: [Doubled.new],
              child: GestureDetector(
                onTap: () => context.of<Counter>(),
                child: const Text('tap'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('tap'));
      expect('${tester.takeException()}', isNot(contains(beside)));
    });
  });
}

class _ReadsCounter extends StatelessWidget {
  const _ReadsCounter({super.key});
  @override
  Widget build(BuildContext context) => Text('${context.of<Counter>().state}');
}
