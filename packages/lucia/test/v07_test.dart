// v0.7: named actions (FR-71), store references (FR-70), the set fast
// path (FR-72).
import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class Cart extends Store<List<String>> {
  Cart(this.badge) : super(const []);
  final Badge badge;

  void add(String item) => action('add', () {
    set([...state, item]);
    badge.bump();
  }, data: item);

  Future<int> addLater(String item) => action('addLater', () async {
    await flush();
    set([...state, item]);
    return state.length;
  }, data: {'item': item});

  void broken() => action('broken', () => update((_) => throw StateError('x')));

  void plain(String item) => set([...state, item]);
}

class Badge extends Store<int> {
  Badge() : super(0);
  void bump() => set(state + 1);
}

class Counted extends Store<int> {
  Counted() : super(0);
  static int readied = 0;
  bool disposedFlag = false;

  @override
  void onReady() => readied++;

  @override
  void dispose() {
    disposedFlag = true;
    super.dispose();
  }
}

void main() {
  late RecordingObserver observer;

  setUp(() {
    observer = RecordingObserver();
    Lucia.observer = observer;
    Lucia.captureMethodNames = true;
  });

  tearDown(() {
    Lucia.observer = null;
    Lucia.log = null;
    Lucia.captureMethodNames = true;
    StoreRef.resetAll();
  });

  group('FR-71 named actions', () {
    test('changes carry the action name and data, also in other stores', () {
      final cart = Cart(Badge())..add('apple');
      expect(observer.methods, ['add', 'add']);
      expect(
        [for (final t in observer.transitions) t.data],
        ['apple', 'apple'],
      );
      expect(observer.transitions.last.store, same(cart.badge));
    });

    test('names survive with stack-trace names off (release builds)', () {
      Lucia.captureMethodNames = false;
      Cart(Badge())
        ..add('apple')
        ..plain('pear');
      expect(observer.methods, ['add', 'add', '<off>']);
      expect(observer.transitions.last.data, isNull);
    });

    test('after await, and the body result is returned', () async {
      final cart = Cart(Badge());
      final length = await cart.addLater('kiwi');
      expect(length, 1);
      expect(observer.methods, ['addLater']);
      expect(observer.transitions.single.data, {'item': 'kiwi'});
    });

    test('errors are reported under the action name', () {
      final cart = Cart(Badge());
      expect(cart.broken, throwsStateError);
      expect(observer.errors.single.$1, 'broken');
    });

    test('the log and its JSON keep the name and data', () {
      final log = Lucia.log = TransitionLog();
      Cart(Badge()).add('fig');
      final json = log.toJson();
      expect(json.first['method'], 'add');
      expect(json.first['data'], 'fig');
      expect(log.entries.first.toString(), contains('add(fig)'));
    });
  });

  test('crash breadcrumbs name the action in release builds', () {
    final crumbs = <String>[];
    Lucia.logger = Logger(level: LogLevel.warn); // production: no trace
    Lucia.crashes = _Crumbs(crumbs);
    addTearDown(Lucia.resetServices);
    Lucia.captureMethodNames = false;
    Cart(Badge()).add('apple');
    expect(crumbs, containsAll(['Cart.add', 'Badge.add']));
    expect(crumbs.join(), isNot(contains('apple')), reason: 'no data');
    // The same crumbs, kept unformatted by Lucia until read:
    final kept = Lucia.breadcrumbs.records.map((r) => '${r.tag}.${r.message}');
    expect(kept, containsAll(['Cart.add: changed', 'Badge.add: changed']));
  });

  group('FR-70 store references', () {
    test('read creates one app-wide instance', () {
      final ref = StoreRef(Counted.new);
      expect(ref.hasInstance, isFalse);
      final a = ref.read();
      expect(ref.read(), same(a));
      expect(ref.instance, same(a));
    });

    test('onReady runs once after creation', () async {
      Counted.readied = 0;
      final ref = StoreRef(Counted.new);
      ref.read();
      ref.read();
      await flush();
      expect(Counted.readied, 1);
    });

    test('reset disposes and forgets; resetAll resets every reference', () {
      final a = StoreRef(Counted.new);
      final b = StoreRef(Counted.new);
      final first = a.read();
      a.reset();
      expect(first.disposedFlag, isTrue);
      expect(a.hasInstance, isFalse);
      expect(a.read(), isNot(same(first)));
      final fromB = b.read();
      StoreRef.resetAll();
      expect(fromB.disposedFlag, isTrue);
      expect(a.hasInstance || b.hasInstance, isFalse);
    });

    test('create makes a new store each time (for Scope)', () {
      final ref = StoreRef(Counted.new);
      expect(ref.create(), isNot(same(ref.create())));
      expect(ref.hasInstance, isFalse);
    });
  });

  group('FR-72 set fast path keeps every rare case', () {
    test('reporting turns on and off with the observer', () {
      final store = CounterStore()..increment();
      expect(observer.transitions, hasLength(1));
      Lucia.observer = null;
      store.increment();
      Lucia.observer = observer;
      store.increment();
      expect(observer.transitions, hasLength(2));
    });

    test('time travel freezes stores, resume unfreezes', () {
      final log = Lucia.log = TransitionLog();
      final store = CounterStore()
        ..increment()
        ..increment();
      log.jumpTo(0);
      expect(store.state, 1);
      store.increment();
      expect(store.state, 1, reason: 'ignored while traveling');
      log.resume();
      store.increment();
      expect(store.state, 3);
    });
  });
}

class _Crumbs extends CrashReporter {
  _Crumbs(this.lines);
  final List<String> lines;

  @override
  bool get liveBreadcrumbs => true;

  @override
  void breadcrumb(String line) => lines.add(line);

  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) {}

  @override
  void user(String? id) {}
}
