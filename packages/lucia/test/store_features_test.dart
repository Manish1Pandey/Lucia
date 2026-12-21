// Store-level features from FEATURE_PARITY.md: effect cleanup, custom
// equality, StoreHooks, observer onAction, interceptors, notify, undo
// filter, collection change details, Source / Atom, onActive / onIdle,
// default concurrency, listen / reaction, keepFor, untracked, Linked,
// TransitionLog.fromJson and the "reads nothing" warning.
// ignore_for_file: invalid_use_of_protected_member

import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
// ignore: implementation_imports
import 'package:lucia/src/core.dart' show Tracker, debugTrackerReadNothing;

import 'support.dart';

final class User {
  User(this.id, this.name);
  final int id;
  String name;
}

class HookedStore extends Store<int> with StoreHooks<int> {
  HookedStore() : super(0);

  final changes = <(int, int)>[];
  final errors = <String>[];
  var active = 0;
  var idle = 0;

  void setTo(int value) => set(value);
  void fail() => update((_) => throw StateError('boom'));

  @override
  void onChange(int previous, int next) => changes.add((previous, next));

  @override
  void onError(String method, Object error, StackTrace stackTrace) =>
      errors.add(method);

  // Clamped to 0..10; 13 is blocked.
  @override
  int intercept(int previous, int next) =>
      next == 13 ? previous : next.clamp(0, 10);

  @override
  void onActive() => active++;

  @override
  void onIdle() => idle++;
}

class UserStore extends Store<User> with StoreHooks<User> {
  UserStore() : super(User(1, 'a'));
  void put(User user) => set(user);
  void rename(String name) {
    state.name = name;
    notify();
  }

  @override
  bool equals(User previous, User next) => previous.id == next.id;
}

class Editor extends Store<String> with Undo<String> {
  Editor() : super('');
  void type(String text) => set(text);

  @override
  bool keepInHistory(String state) => state != 'typing…';
}

class Saver extends Store<List<String>> {
  Saver() : super(const []);
  Future<int> save(String id, Duration delay) => action('save', () async {
    await Future<void>.delayed(delay);
    set([...state, id]);
    return state.length;
  });

  Future<int> saveWith(String id, Duration delay) =>
      action('saveWith', () async {
        await Future<void>.delayed(delay);
        set([...state, id]);
        return state.length;
      }, concurrency: Concurrency.droppable);
}

class Watcher extends Store<List<(String?, String?)>> {
  Watcher(this.auth, {Duration? debounce}) : super(const []) {
    listen(
      () => auth.state,
      (was, now) => set([...state, (was, now)]),
      debounce: debounce,
    );
  }
  final Cell<String?> auth;
}

class LabeledCounter extends Store<int> {
  LabeledCounter() : super(0, label: 'counter');
  void bump() => set(state + 1);
}

Future<void> pump([int ms = 0]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  tearDown(() {
    Lucia.observer = null;
    Lucia.log = null;
    Lucia.defaultConcurrency = Concurrency.concurrent;
  });

  group('effect cleanup (onCleanup)', () {
    test('runs before the next run and on dispose', () {
      final count = Cell(0);
      final log = <String>[];
      final effect = Effect(() {
        final n = count.state;
        log.add('run $n');
        onCleanup(() => log.add('clean $n'));
      });
      count.set(1);
      effect.dispose();
      expect(log, ['run 0', 'clean 0', 'run 1', 'clean 1']);
      count.set(2);
      expect(log, hasLength(4));
    });

    test('several cleanups run newest first; a store effect cleans up '
        'on store dispose', () {
      final log = <String>[];
      final store = Cell(0);
      final owner = _EffectOwner(store, log);
      expect(log, ['run']);
      owner.dispose();
      expect(log, ['run', 'b', 'a']);
    });

    test('outside an effect it throws', () {
      expect(() => onCleanup(() {}), throwsStateError);
    });
  });

  group('custom equality', () {
    test('Cell(equals:) skips values the function calls equal', () {
      final user = Cell(User(1, 'a'), equals: (a, b) => a.id == b.id);
      var calls = 0;
      user.addListener(() => calls++);
      user.set(User(1, 'b'));
      expect(calls, 0);
      expect(user.state.name, 'a');
      user.set(User(2, 'c'));
      expect(calls, 1);
      expect(user.state.id, 2);
    });

    test('StoreHooks.equals', () {
      final store = UserStore();
      var calls = 0;
      store.addListener(() => calls++);
      store.put(User(1, 'z'));
      expect(calls, 0);
      store.put(User(3, 'z'));
      expect(calls, 1);
    });

    test('Derived(equals:) keeps readers quiet for equal results', () {
      final items = Cell([1, 2]);
      final copy = Derived(
        () => [...items.state],
        equals: (a, b) => a.length == b.length,
      );
      var calls = 0;
      copy.addListener(() => calls++);
      expect(copy.state, [1, 2]);
      items.set([3, 4]);
      expect(calls, 0);
      expect(copy.state, [1, 2]); // the equal result is not taken
      items.set([1, 2, 3]);
      expect(calls, 1);
      expect(copy.state, [1, 2, 3]);
    });
  });

  group('StoreHooks', () {
    test('onChange gets previous and next after every change', () {
      final store = HookedStore()
        ..setTo(3)
        ..setTo(3)
        ..setTo(5);
      expect(store.changes, [(0, 3), (3, 5)]);
    });

    test('onError gets the store\'s own errors', () {
      final store = HookedStore();
      expect(store.fail, throwsStateError);
      expect(store.errors, hasLength(1));
    });

    test('intercept rewrites and blocks', () {
      final store = HookedStore()..setTo(50);
      expect(store.state, 10);
      store.setTo(13);
      expect(store.state, 10);
      store.setTo(-4);
      expect(store.state, 0);
    });

    test('onActive / onIdle follow the first and last listener', () {
      final store = HookedStore();
      void a() {}
      void b() {}
      store.addListener(a);
      store.addListener(b);
      expect((store.active, store.idle), (1, 0));
      store.removeListener(a);
      expect(store.idle, 0);
      store.removeListener(b);
      expect((store.active, store.idle), (1, 1));
      final effect = Effect(() => store.state);
      expect(store.active, 2);
      effect.dispose();
      expect(store.idle, 2);
    });
  });

  group('observer onAction', () {
    test('called for an action that changes nothing', () {
      final observer = _ActionObserver();
      Lucia.observer = observer;
      final store = LabeledCounter();
      final changed = Lucia.action('refresh', () => 1, data: 'x');
      expect(changed, 1);
      store.action('noop', () {});
      expect(observer.actions, [(null, 'refresh', 'x'), (store, 'noop', null)]);
      expect(observer.transitions, isEmpty);
    });

    test('MultiObserver forwards onAction', () {
      final one = _ActionObserver();
      final two = _ActionObserver();
      Lucia.observer = MultiObserver([one, two]);
      Lucia.action('go', () {});
      expect(one.actions, hasLength(1));
      expect(two.actions, hasLength(1));
    });
  });

  group('interceptors', () {
    test('rewrite, block, and stop when removed', () {
      final count = Cell(0);
      final stop = Lucia.addInterceptor(
        (store, previous, next) => identical(store, count) && next == 7
            ? previous
            : next is int && next > 100
            ? 100
            : next,
      );
      count.set(7);
      expect(count.state, 0);
      count.set(500);
      expect(count.state, 100);
      stop.dispose();
      count.set(7);
      expect(count.state, 7);
    });

    test('a wrong type is an error; undo is not intercepted', () {
      final editor = Editor()..type('a');
      final count = Cell(0);
      final stop = Lucia.addInterceptor(
        (store, previous, next) => store is Editor ? previous : 'text',
      );
      expect(() => count.set(1), throwsStateError);
      expect(count.state, 0);
      editor.type('b');
      expect(editor.state, 'a');
      editor.undo();
      expect(editor.state, '');
      stop.dispose();
      Lucia.removeInterceptor((store, previous, next) => next); // unknown: ok
    });
  });

  group('notify()', () {
    test('Store.notify after an in-place change notifies and reports', () {
      final observer = RecordingObserver();
      Lucia.observer = observer;
      final store = UserStore();
      var calls = 0;
      store.addListener(() => calls++);
      store.rename('b');
      expect(calls, 1);
      expect(store.state.name, 'b');
      expect(observer.transitions.single.method, 'rename');
    });

    test('Cell.notify is public; nothing after dispose', () {
      final list = Cell(<int>[]);
      var calls = 0;
      list.addListener(() => calls++);
      list.state.add(1);
      list.notify();
      expect(calls, 1);
      list.dispose();
      list.notify();
      expect(calls, 1);
    });

    test('a Watch-like tracker reruns after notify', () {
      final list = Cell(<int>[]);
      var runs = 0;
      final effect = Effect(() {
        list.state;
        runs++;
      });
      list.notify();
      expect(runs, 2);
      effect.dispose();
    });
  });

  test('Undo.keepInHistory skips passing states', () {
    final editor = Editor()
      ..type('a')
      ..type('typing…')
      ..type('ab');
    editor.undo();
    expect(editor.state, 'a');
    editor.undo();
    expect(editor.state, '');
    editor.redo();
    editor.redo();
    expect(editor.state, 'ab');
  });

  group('collection change details', () {
    test('ListCell reports index, removed and added', () {
      final todos = ListCell<String>(['a', 'b']);
      final changes = <String>[];
      final sub = todos.onChange(
        (c) =>
            changes.add('${c.kind.name}@${c.index} -${c.removed} +${c.added}'),
      );
      todos
        ..add('c')
        ..insert(0, 'z')
        ..removeAt(1)
        ..[0] = 'y'
        ..removeLast()
        ..add('d');
      todos.sort();
      todos.clear();
      expect(changes, [
        'insert@2 -[] +[c]',
        'insert@0 -[] +[z]',
        'remove@1 -[a] +[]',
        'replace@0 -[z] +[y]',
        'remove@2 -[c] +[]',
        'insert@2 -[] +[d]',
        'replace@0 -[y, b, d] +[b, d, y]',
        'remove@0 -[b, d, y] +[]',
      ]);
      sub.dispose();
      todos.add('x');
      expect(changes, hasLength(8));
    });

    test('change details come with reporting on too, in a batch too', () {
      Lucia.observer = RecordingObserver();
      final list = ListCell<int>();
      final changes = <ListChange<int>>[];
      list.onChange(changes.add);
      batch(() {
        list.add(1);
        list.add(2);
      });
      expect(
        [for (final c in changes) c.added],
        [
          [1],
          [2],
        ],
      );
    });

    test('SetCell and MapCell', () {
      final tags = SetCell<String>({'a'});
      final setChanges = <SetChange<String>>[];
      tags.onChange(setChanges.add);
      tags
        ..add('b')
        ..remove('a')
        ..add('b');
      expect(setChanges, hasLength(2));
      expect(setChanges[0].added, {'b'});
      expect(setChanges[1].removed, {'a'});

      final prices = MapCell<String, int>({'a': 1});
      final mapChanges = <MapChange<String, int>>[];
      prices.onChange(mapChanges.add);
      prices['b'] = 2;
      prices['a'] = 5;
      prices.remove('b');
      expect(mapChanges[0].added, {'b': 2});
      expect(mapChanges[1].updated, {'a': 5});
      expect(mapChanges[2].removed, {'b': 2});
    });
  });

  group('Source and Atom', () {
    test('Source reads, subscribes while followed, and stops', () {
      var outside = 1;
      void Function()? changed;
      var subscriptions = 0;
      final source = Source<int>(
        read: () => outside,
        subscribe: (notify) {
          subscriptions++;
          changed = notify;
          return () => changed = null;
        },
      );
      expect(source.peek, 1);
      outside = 2;
      expect(source.peek, 2);
      final seen = <int>[];
      final effect = Effect(() => seen.add(source.state));
      expect(subscriptions, 1);
      outside = 3;
      changed!();
      changed!(); // same value: nothing
      expect(seen, [2, 3]);
      final doubled = Derived(() => source.state * 2);
      expect(doubled.peek, 6);
      effect.dispose();
      expect(changed, isNull);
      source.dispose();
    });

    test('Atom tells followers about reads and changes', () {
      var observed = 0;
      var unobserved = 0;
      final atom = Atom(
        onObserved: () => observed++,
        onUnobserved: () => unobserved++,
      );
      var value = 0;
      int read() {
        atom.reportRead();
        return value;
      }

      final seen = <int>[];
      final effect = Effect(() => seen.add(read()));
      expect(atom.isObserved, isTrue);
      value = 5;
      atom.reportChanged();
      expect(seen, [0, 5]);
      effect.dispose();
      expect((observed, unobserved), (1, 1));
      atom.dispose();
      atom.reportChanged();
      expect(atom.isDisposed, isTrue);
    });
  });

  group('default concurrency', () {
    test('sequential runs same-name async actions in call order', () async {
      Lucia.defaultConcurrency = Concurrency.sequential;
      final store = Saver();
      final a = store.save('a', const Duration(milliseconds: 30));
      final b = store.save('b', Duration.zero);
      expect(await b, 2);
      expect(await a, 1);
      expect(store.state, ['a', 'b']);
    });

    test('droppable returns the running call', () async {
      Lucia.defaultConcurrency = Concurrency.droppable;
      final store = Saver();
      final a = store.save('a', const Duration(milliseconds: 10));
      final b = store.save('b', Duration.zero);
      expect(await b, 1); // b got a's result
      await a;
      expect(store.state, ['a']);
      await store.save('c', Duration.zero);
      expect(store.state, ['a', 'c']);
    });

    test('restartable keeps only the latest call\'s changes', () async {
      Lucia.defaultConcurrency = Concurrency.restartable;
      final store = Saver();
      final a = store.save('a', const Duration(milliseconds: 20));
      final b = store.save('b', Duration.zero);
      await Future.wait([a, b]);
      expect(store.state, ['b']);
    });

    test('concurrent (default) and sync actions are untouched', () async {
      final store = Saver();
      final a = store.save('a', const Duration(milliseconds: 20));
      final b = store.save('b', Duration.zero);
      await Future.wait([a, b]);
      expect(store.state, ['b', 'a']);
      Lucia.defaultConcurrency = Concurrency.sequential;
      expect(store.action('sync', () => 4), 4);
    });
  });

  group('listen / reaction', () {
    test('gets previous and next; not at first', () {
      final auth = Cell<String?>(null);
      final watcher = Watcher(auth);
      expect(watcher.state, isEmpty);
      auth.set('ann');
      auth.set(null);
      expect(watcher.state, [(null, 'ann'), ('ann', null)]);
      watcher.dispose();
      auth.set('bob');
      expect(watcher.state, hasLength(2));
    });

    test('debounce reports the burst once', () async {
      final auth = Cell<String?>(null);
      final watcher = Watcher(auth, debounce: const Duration(milliseconds: 20));
      auth
        ..set('a')
        ..set('ab')
        ..set('abc');
      expect(watcher.state, isEmpty);
      await pump(60);
      expect(watcher.state, [(null, 'abc')]);
      watcher.dispose();
    });

    test('reaction(now: true) and untracked reads', () {
      final query = Cell('q');
      final other = Cell(0);
      final seen = <String>[];
      final sub = reaction(
        () => query.state,
        (was, now) => seen.add('$was>$now:${other.state}'),
        now: true,
      );
      other.set(1); // read in then: not followed
      query.set('r');
      expect(seen, ['q>q:0', 'q>r:1']);
      sub.dispose();
    });

    test('untracked blocks subscriptions', () {
      final a = Cell(0);
      final b = Cell(0);
      var runs = 0;
      final effect = Effect(() {
        a.state;
        untracked(() => b.state);
        runs++;
      });
      b.set(1);
      expect(runs, 1);
      a.set(1);
      expect(runs, 2);
      effect.dispose();
    });
  });

  test('Linked resets when its source changes, keeps local edits until', () {
    final sizes = Cell(['S', 'M', 'L']);
    final selected = Linked(() => sizes.state.first);
    expect(selected.state, 'S');
    selected.set('L');
    expect(selected.value, 'L');
    sizes.set(['XS', 'S']);
    expect(selected.state, 'XS');
    selected.dispose();
    sizes.set(['M']);
    expect(selected.peek, 'XS');
  });

  group('StoreRef keepFor', () {
    test('kept for the duration after the last listener', () async {
      final ref = StoreRef(
        () => Cell(0),
        keepFor: const Duration(milliseconds: 40),
      );
      expect(ref.autoDispose, isTrue);
      final first = ref.instance;
      void listener() {}
      first.addListener(listener);
      first.removeListener(listener);
      await pump(10);
      expect(identical(ref.instance, first), isTrue);
      // Back within the time: kept, and the wait restarts on leaving.
      first.addListener(listener);
      await pump(50);
      expect(first.isDisposed, isFalse);
      first.removeListener(listener);
      await pump(80);
      expect(first.isDisposed, isTrue);
      expect(identical(ref.instance, first), isFalse);
      ref.reset();
    });

    test('family members too', () async {
      final family = StoreRef.family(
        Cell<int>.new,
        keepFor: const Duration(milliseconds: 10),
      );
      final member = family(1).instance;
      await pump(40);
      expect(member.isDisposed, isTrue);
    });
  });

  test('TransitionLog.fromJson re-imports an exported session', () {
    Lucia.log = TransitionLog();
    final count = Cell(0, label: 'count');
    final counter = LabeledCounter();
    count.set(1);
    counter.bump();
    count.set(2);
    final saved = jsonEncode(Lucia.log!.toJson());
    Lucia.log = null;

    final count2 = Cell(0, label: 'count');
    final counter2 = LabeledCounter();
    final imported = TransitionLog.fromJson(
      jsonDecode(saved) as List<Object?>,
      stores: [count2, counter2],
    );
    expect(imported.length, 3);
    expect(imported.entries.first.store, same(count2));
    imported.jumpTo(1);
    expect((count2.state, counter2.state), (1, 1));
    imported.resume();
    expect((count2.state, counter2.state), (0, 0));

    final partial = TransitionLog.fromJson(
      jsonDecode(saved) as List<Object?>,
      stores: [counter2],
    );
    expect(partial.length, 1);
  });

  group('reads-nothing warning', () {
    test('a Derived that reads no store logs one warning', () {
      final sink = MemorySink();
      final saved = Lucia.logger;
      Lucia.logger = Logger(sinks: [sink]);
      addTearDown(() => Lucia.logger = saved);
      final constant = Derived(() => 42);
      expect(constant.peek, 42);
      expect(sink.dump(), contains('read no store'));
      final count = Cell(0);
      sink.clear();
      expect(Derived(() => count.state).peek, 0);
      expect(sink.records, isEmpty);
    });

    test('debugTrackerReadNothing', () {
      final count = Cell(0);
      final tracker = Tracker(() {});
      tracker.track(() => 1, subscribe: false);
      expect(debugTrackerReadNothing(tracker), isTrue);
      tracker.track(() => count.state, subscribe: false);
      expect(debugTrackerReadNothing(tracker), isFalse);
    });
  });

  group('QueueCell', () {
    test('a Queue and a store: both ends, one change per call', () {
      final jobs = QueueCell<String>(['b']);
      expect(jobs, isA<Queue<String>>());
      var calls = 0;
      jobs.addListener(() => calls++);
      jobs
        ..add('c')
        ..addFirst('a');
      expect(jobs.toList(), ['a', 'b', 'c']);
      expect(jobs.removeFirst(), 'a');
      expect(jobs.removeLast(), 'c');
      expect(calls, 4);
      jobs.remove('x'); // nothing
      jobs.removeWhere((e) => e == 'z'); // nothing
      expect(calls, 4);
      jobs.addAll(['d', 'e']);
      jobs.retainWhere((e) => e != 'd');
      expect(jobs.toList(), ['b', 'e']);
      jobs.clear();
      expect(jobs.isEmpty, isTrue);
      expect(jobs.removeFirst, throwsStateError);
      expect(calls, 7);
    });

    test('tracked reads; read-only state; observer sees copies', () {
      final observer = RecordingObserver();
      Lucia.observer = observer;
      final queue = QueueCell<int>();
      final lengths = <int>[];
      final effect = Effect(() => lengths.add(queue.length));
      queue.add(1);
      queue.add(2);
      expect(lengths, [0, 1, 2]);
      expect(() => queue.state.add(3), throwsUnsupportedError);
      expect(observer.transitions.last.previous.toString(), '{1}');
      expect(observer.transitions.last.next.toString(), '{1, 2}');
      final sum = Derived(() => queue.state.fold(0, (a, b) => a + b));
      expect(sum.peek, 3);
      queue.addFirst(10);
      expect(sum.peek, 13);
      queue.set(Queue.of([5]));
      expect(queue.toList(), [5]);
      effect.dispose();
    });
  });

  group('DerivedStore', () {
    test('re-creates (disposing the old one) when a read store changes', () {
      final auth = Cell<String?>('ana');
      final cart = DerivedStore(() => Cell<String>('cart of ${auth.state}'));
      final first = cart.state;
      expect(first.state, 'cart of ana');
      final seen = <String>[];
      final effect = Effect(() => seen.add(cart.state.state));
      auth.set('ben');
      expect(first.isDisposed, isTrue);
      expect(cart.state.state, 'cart of ben');
      expect(seen, ['cart of ana', 'cart of ben']);
      effect.dispose();
      final last = cart.peek;
      cart.dispose();
      expect(last.isDisposed, isTrue);
    });

    test('made lazily; untracked reads do not re-create', () {
      final a = Cell(0);
      final b = Cell(0);
      var made = 0;
      final holder = DerivedStore(() {
        made++;
        return Cell(a.state + untracked(() => b.state));
      });
      expect(made, 0);
      holder.peek;
      b.set(1);
      holder.peek;
      expect(made, 1);
      a.set(1);
      expect(holder.peek.state, 2);
      expect(made, 2);
      holder.dispose();
    });
  });

  test('StoreRef tag: two instances of one type side by side', () {
    final cart = StoreRef(() => Cell(0));
    final wishlist = StoreRef(() => Cell(0), tag: 'wishlist');
    cart.instance.set(1);
    wishlist.instance.set(2);
    expect((cart.instance.state, wishlist.instance.state), (1, 2));
    expect(wishlist.tag, 'wishlist');
    expect('$wishlist', contains('tag: wishlist'));
    cart.reset();
    wishlist.reset();
  });

  test('action(concurrency:) per call overrides the default', () async {
    final store = Saver();
    final a = store.saveWith('a', const Duration(milliseconds: 20));
    final b = store.saveWith('b', Duration.zero);
    expect(await b, 1); // dropped: got a's result
    await a;
    expect(store.state, ['a']);
  });
}

class _EffectOwner extends Store<int> {
  _EffectOwner(Cell<int> source, List<String> log) : super(0) {
    effect(() {
      source.state;
      log.add('run');
      onCleanup(() => log.add('a'));
      onCleanup(() => log.add('b'));
    });
  }
}

class _ActionObserver extends LuciaObserver {
  final actions = <(Object?, String, Object?)>[];
  final transitions = <Transition<Object?>>[];

  @override
  void onAction(Readable<Object?>? store, String name, Object? data) =>
      actions.add((store, name, data));

  @override
  void onTransition(Transition<Object?> transition) =>
      transitions.add(transition);
}
