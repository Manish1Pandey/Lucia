// v0.8: collections changed in place (FR-73), strict actions (FR-75).
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class Todos extends Store<int> {
  Todos() : super(0);
  final items = ListCell<String>();

  void addItem(String s) => items.add(s);

  Future<void> slowAdd(String s) => restartable(slowAdd, () async {
    await flush();
    items.add(s);
  });
}

class Counter extends Store<int> with Undo<int> {
  Counter() : super(0);
  void plus() => set(state + 1);
  void plusNamed() => action('plus', () => set(state + 1));
  Future<void> plusLater() => action('plusLater', () async {
    await flush();
    set(state + 1);
  });
}

class Mirror extends Store<int> {
  Mirror(Cell<int> source) : super(0) {
    effect(() => set(source.state * 10));
  }
}

class Saved extends Store<int> with Persist<int> {
  Saved() : super(0);
  @override
  String get persistKey => 'saved';
  @override
  Object? toJson(int state) => state;
  @override
  int fromJson(Object? json) => json! as int;
}

void main() {
  late RecordingObserver observer;
  var notified = 0;
  void count() => notified++;

  setUp(() {
    observer = RecordingObserver();
    Lucia.observer = observer;
    Lucia.captureMethodNames = true;
    notified = 0;
  });

  tearDown(() {
    Lucia.observer = null;
    Lucia.log = null;
    Lucia.actionRule = ActionRule.optional;
  });

  group('FR-73 ListCell', () {
    test('every mutating call is one change; no-ops notify nothing', () {
      final items = ListCell<int>([3, 1])..addListener(count);
      items.add(2);
      items.addAll([5, 4]);
      items.removeWhere((e) => e > 3);
      items.sort();
      expect(items, [1, 2, 3]);
      expect(notified, 4);
      expect(observer.transitions, hasLength(4));
      // no-ops
      items.remove(99);
      items.removeWhere((e) => e > 50);
      items[0] = 1;
      items.addAll(const []);
      ListCell<int>()
        ..addListener(count)
        ..clear();
      expect(notified, 4);
    });

    test('transitions carry independent before/after copies', () {
      final items = ListCell<String>(['a']);
      items.add('b');
      items.add('c');
      final first = observer.transitions.first;
      expect(first.previous, ['a']);
      expect(first.next, ['a', 'b']);
      expect(observer.transitions.last.next, ['a', 'b', 'c']);
    });

    test('state and peek are read-only live views', () {
      final items = ListCell<int>([1]);
      expect(() => items.state.add(2), throwsUnsupportedError);
      items.add(2);
      expect(items.peek, [1, 2]);
    });

    test(
      'set copies; update gets the view; a no-op update notifies nothing',
      () {
        final source = [1, 2];
        final items = ListCell<int>()..addListener(count);
        items.set(source);
        source.add(3);
        expect(items, [1, 2]);
        items.update((s) => [...s, 9]);
        expect(items, [1, 2, 9]);
        items.update((s) => s);
        expect(notified, 2);
      },
    );

    test('derived values and length reads follow changes', () {
      final items = ListCell<int>();
      final total = Derived(() => items.fold(0, (a, b) => a + b));
      final size = Derived(() => items.length);
      total.addListener(() {});
      items
        ..add(4)
        ..add(6);
      expect(total.state, 10);
      expect(size.state, 2);
      items.removeAt(0);
      expect(total.state, 6);
    });

    test('the method name is the store method that changed it', () {
      Todos().addItem('x');
      expect(observer.methods, ['addItem']);
    });

    test('disposed: changes are ignored', () {
      final items = ListCell<int>()..dispose();
      items.add(1);
      expect(items.peek, isEmpty);
    });

    test('changes from a cancelled task run are ignored', () async {
      final todos = Todos();
      final first = todos.slowAdd('old');
      final second = todos.slowAdd('new');
      await Future.wait([first, second]);
      expect(todos.items, ['new']);
    });

    test('time travel shows past contents and blocks changes', () {
      final log = Lucia.log = TransitionLog();
      final items = ListCell<String>()
        ..add('a')
        ..add('b')
        ..add('c');
      log.jumpTo(0);
      expect(items, ['a']);
      items.add('ignored');
      expect(items, ['a']);
      log.resume();
      expect(items, ['a', 'b', 'c']);
      expect(log.toJson().last['next'], ['a', 'b', 'c']);
    });

    test('in release-like mode (nothing reporting) no copies are made', () {
      Lucia.observer = null;
      final items = ListCell<int>()..addListener(count);
      for (var i = 0; i < 1000; i++) {
        items.add(i);
      }
      expect(notified, 1000);
      expect(items.length, 1000);
    });
  });

  group('FR-73 SetCell and MapCell', () {
    test('SetCell: adds and removes only when they change something', () {
      final tags = SetCell<String>()..addListener(count);
      expect(tags.add('a'), isTrue);
      expect(tags.add('a'), isFalse);
      tags.addAll(['a', 'b']);
      expect(tags.remove('zz'), isFalse);
      tags.removeAll(['b', 'q']);
      expect(tags, {'a'});
      expect(notified, 3);
      expect(() => tags.state.add('x'), throwsUnsupportedError);
    });

    test('MapCell: map operations, updateKey, putIfAbsent, no-ops', () {
      final stock = MapCell<String, int>({'apple': 3})..addListener(count);
      stock['apple'] = 3; // same value
      stock['pear'] = 1;
      expect(stock.update('apple', (n) => n - 1), 2);
      expect(stock.putIfAbsent('pear', () => 99), 1);
      expect(stock.putIfAbsent('fig', () => 5), 5);
      expect(stock.remove('nope'), isNull);
      stock.removeWhere((k, v) => v > 4);
      expect(stock.state, {'apple': 2, 'pear': 1});
      expect(notified, 4);
      expect(() => stock.update('kiwi', (n) => n), throwsArgumentError);
      expect(stock, isA<Map<String, int>>());
      Map<String, int> asMap(Map<String, int> m) => m;
      expect(asMap(stock)['apple'], 2);
      final size = Derived(() => stock.length);
      expect(size.state, 2);
      stock.clear();
      expect(size.state, 0);
    });
  });

  group('FR-77 AsyncCell', () {
    test(
      'load is public; reload repeats the last fetch; set is public',
      () async {
        var calls = 0;
        final cell = AsyncCell<int>();
        await cell.reload(); // nothing loaded yet
        expect(calls, 0);
        await cell.load(() => ++calls);
        expect(cell.state, const AsyncData(1));
        await cell.reload();
        expect(cell.state, const AsyncData(2));
        cell.set(const AsyncData(9));
        expect(cell.state.data, 9);
      },
    );

    test(
      'loadDebounced: one fetch after the quiet time, latest wins',
      () async {
        final asked = <String>[];
        final cell = AsyncCell<String>.data('');
        Future<String> search(String q) async {
          asked.add(q);
          await Future<void>.delayed(
            Duration(milliseconds: q == 'slow' ? 80 : 5),
          );
          return q;
        }

        for (final q in ['a', 'ap', 'app']) {
          unawaited(
            cell.loadDebounced(
              const Duration(milliseconds: 20),
              () => search(q),
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(asked, ['app']);
        expect(cell.state, const AsyncData('app'));

        // A slow older answer never replaces a newer one.
        unawaited(
          cell.loadDebounced(
            const Duration(milliseconds: 1),
            () => search('slow'),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        unawaited(
          cell.loadDebounced(
            const Duration(milliseconds: 1),
            () => search('fast'),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(cell.state, const AsyncData('fast'));
      },
    );

    test('errors become AsyncError and reload retries', () async {
      var fail = true;
      final cell = AsyncCell<int>();
      await cell.load(() => fail ? throw StateError('offline') : 1);
      expect(cell.state, isA<AsyncError<int>>());
      fail = false;
      await cell.reload();
      expect(cell.state, const AsyncData(1));
    });
  });

  group('FR-74 StoreRef families and auto-dispose', () {
    tearDown(StoreRef.resetAll);

    test('one app-wide member per key; equal keys give equal refs', () {
      final product = StoreRef.family(Cell<String>.new);
      expect(product('a'), product('a'));
      expect(product('a'), isNot(product('b')));
      final a = product('a').read();
      expect(product('a').instance, same(a));
      expect(product('b').read().state, 'b');
      expect(product.keys, unorderedEquals(['a', 'b']));
      expect({product('a'), product('a')}, hasLength(1));
    });

    test('reset per key, family resetAll, and StoreRef.resetAll', () {
      final product = StoreRef.family(Cell<String>.new);
      final a = product('a').read();
      product.reset('a');
      expect(a.isDisposed, isTrue);
      expect(product('a').hasInstance, isFalse);
      final b = product('b').read();
      product('b').reset();
      expect(b.isDisposed, isTrue);
      final c = product('c').read();
      StoreRef.resetAll();
      expect(c.isDisposed, isTrue);
      expect(product.keys, isEmpty);
    });

    test('autoDispose: unlistened instances go after a microtask', () async {
      final ref = StoreRef(() => Cell(0), autoDispose: true);
      final first = ref.read();
      await flush();
      expect(first.isDisposed, isTrue);
      expect(ref.hasInstance, isFalse);

      final second = ref.read();
      void listener() {}
      second.addListener(listener);
      await flush();
      expect(second.isDisposed, isFalse, reason: 'listened to');

      // Moving in the tree: removed and re-added in the same turn.
      second
        ..removeListener(listener)
        ..addListener(listener);
      await flush();
      expect(second.isDisposed, isFalse);

      second.removeListener(listener);
      await flush();
      expect(second.isDisposed, isTrue);
      expect(ref.read(), isNot(same(second)));
    });

    test(
      'autoDispose families: members go when unwatched, through Derived',
      () async {
        final product = StoreRef.family(Cell<int>.new, autoDispose: true);
        final member = product(1).read();
        final doubled = Derived(() => member.state * 2);
        void listener() {}
        doubled.addListener(listener);
        await flush();
        expect(member.isDisposed, isFalse);
        doubled.removeListener(listener);
        await flush();
        expect(member.isDisposed, isTrue);
        expect(product.keys, isEmpty);
      },
    );

    test('without autoDispose, nothing is disposed by itself', () async {
      final ref = StoreRef(() => Cell(0));
      final cell = ref.read();
      await flush();
      expect(cell.isDisposed, isFalse);
    });
  });

  group('FR-75 strict actions', () {
    test('optional (default): anything goes, no warnings', () {
      Counter().plus();
      expect(observer.transitions, hasLength(1));
    });

    test('required: a change outside an action throws and changes nothing', () {
      Lucia.actionRule = ActionRule.required;
      final counter = Counter();
      expect(
        counter.plus,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('Counter.plus'), contains("action('plus'")),
          ),
        ),
      );
      expect(counter.state, 0);
      counter.plusNamed();
      expect(counter.state, 1);
    });

    test('required: after await inside an action is fine', () async {
      Lucia.actionRule = ActionRule.required;
      final counter = Counter();
      await counter.plusLater();
      expect(counter.state, 1);
    });

    test(
      'required: collections and cells follow it; Lucia.action names them',
      () {
        Lucia.actionRule = ActionRule.required;
        final items = ListCell<int>();
        final cell = Cell(0);
        expect(() => items.add(1), throwsStateError);
        expect(() => cell.set(1), throwsStateError);
        expect(items.peek, isEmpty);
        Lucia.action('fill', () {
          items.add(1);
          cell.set(1);
        });
        expect(items.peek, [1]);
        expect(observer.methods, ['fill', 'fill']);
      },
    );

    test('warn: one warning per store type and method, change kept', () {
      final sink = MemorySink();
      Lucia.logger = Logger(level: LogLevel.warn, sinks: [sink]);
      Lucia.actionRule = ActionRule.warn;
      final counter = Counter()
        ..plus()
        ..plus();
      expect(counter.state, 2);
      final warnings = sink.records
          .where(
            (r) => r.message.contains('requires changes inside a named action'),
          )
          .toList();
      expect(warnings, hasLength(1));
      expect(warnings.single.message, contains('Counter.plus'));
    });

    test('exempt: undo/redo, effects, persistence restore, time travel', () {
      Lucia.actionRule = ActionRule.required;
      final counter = Counter()..plusNamed();
      counter.undo();
      expect(counter.state, 0);
      counter.redo();
      expect(counter.state, 1);

      final source = Cell(1);
      final mirror = Mirror(source);
      expect(mirror.state, 10);
      Lucia.action('bump', () => source.set(2));
      expect(mirror.state, 20);

      Lucia.storage = MemoryStorage()..write('saved', 7);
      expect(Saved().state, 7);

      final log = Lucia.log = TransitionLog();
      final c2 = Counter()
        ..plusNamed()
        ..plusNamed();
      log.jumpTo(0);
      expect(c2.state, 1);
      log.resume();
      expect(c2.state, 2);
    });
  });
}
