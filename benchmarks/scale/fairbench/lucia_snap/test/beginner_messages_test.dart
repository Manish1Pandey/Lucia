// Plain-words messages for common beginner mistakes (debug builds only):
// a store changed after it was disposed, and the strict action rule.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugResetDisposedWarnings;

class Timerish extends Store<int> {
  Timerish() : super(0);
  void tick() => set(state + 1);

  /// Changes the store from a Lucia task, which dispose cancels.
  Future<void> slowTick(Completer<void> gate) => droppable(slowTick, () async {
    await gate.future;
    set(state + 1);
  });
}

class Loader extends AsyncStore<int> {
  Loader();
  Future<void> fetch() => load(() async => 1);
}

class Strict extends Store<int> {
  Strict() : super(0);
  void plus() => set(state + 1);
}

void main() {
  late MemorySink sink;

  List<String> warnings(String text) => [
    for (final r in sink.records)
      if (r.message.contains(text)) r.message,
  ];

  setUp(() {
    sink = MemorySink();
    Lucia.logger = Logger(level: LogLevel.warn, sinks: [sink]);
    debugResetDisposedWarnings();
  });

  tearDown(() {
    Lucia.actionRule = ActionRule.optional;
    Lucia.captureMethodNames = true;
  });

  group('changed after dispose', () {
    const text = 'was changed after it was disposed';

    test('a store set after dispose says what happened and what to do', () {
      final store = Timerish()..dispose();
      store.tick();
      store.tick();
      expect(store.state, 0);
      final found = warnings(text);
      expect(found, hasLength(1), reason: 'once per store type');
      expect(
        found.single,
        'Lucia: Timerish was changed after it was disposed, so nothing '
        'happened. Usually this means its screen is already closed. Stop '
        'the timer, stream or request that still changes it (cancel it in '
        'dispose, or start it with a store task such as restartable, which '
        'Lucia cancels for you), or check the screen is still open before '
        'changing it.',
      );
    });

    test('a Cell, a ListCell and a MapCell are named with their label', () {
      final cell = Cell(0, label: 'count')..dispose();
      final list = ListCell<int>()..dispose();
      final map = MapCell<String, int>()..dispose();
      cell.set(1);
      list.add(1);
      map['a'] = 1;
      expect(warnings(text), [
        contains("Cell<int> 'count' was changed after it was disposed"),
        contains('ListCell<int> was changed after it was disposed'),
        contains('MapCell<String, int> was changed after it was disposed'),
      ]);
    });

    test('load after dispose warns', () async {
      final loader = Loader()..dispose();
      await loader.fetch();
      expect(warnings(text), [contains('Loader was changed after')]);
    });

    test(
      'no warning: a Lucia task cancelled by dispose stays silent',
      () async {
        final store = Timerish();
        final gate = Completer<void>();
        final done = store.slowTick(gate);
        store.dispose();
        gate.complete();
        await done;
        expect(store.state, 0);
        expect(warnings(text), isEmpty);
      },
    );

    test('no warning: changes before dispose, and dispose itself', () {
      final store = Timerish()
        ..tick()
        ..dispose()
        ..dispose();
      expect(store.state, 1);
      expect(sink.records, isEmpty);
    });

    test('respects the log level', () {
      Lucia.logger = Logger(level: LogLevel.error, sinks: [sink]);
      Timerish()
        ..dispose()
        ..tick();
      expect(sink.records, isEmpty);
    });
  });

  group('strict action rule', () {
    test('names the method and says how to wrap the change', () {
      Lucia.actionRule = ActionRule.warn;
      Strict().plus();
      expect(warnings('Lucia.actionRule'), [
        "Lucia: Strict.plus changed state. Lucia.actionRule requires changes "
            "inside a named action. Wrap this change: action('plus', () => "
            "...).",
      ]);
    });

    test('without a method name it still says what to do', () {
      Lucia.captureMethodNames = false;
      Lucia.actionRule = ActionRule.required;
      expect(
        Strict().plus,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(
              startsWith(
                'Lucia: Strict changed state. Lucia.actionRule requires '
                "changes inside a named action. Wrap this change: "
                "action('name', () => ...).",
              ),
              isNot(contains('outside an action')),
            ),
          ),
        ),
      );
    });
  });
}
