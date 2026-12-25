// v0.8 adversarial tests: edge cases for collections (FR-73), StoreRef
// families / auto-dispose (FR-74), strict actions (FR-75) and AsyncCell
// (FR-77). Tests that expose a real bug are kept with `skip: 'BUG: ...'`.
import 'dart:async';
import 'dart:math';

import 'package:lucia/lucia.dart';
// ignore: implementation_imports
import 'package:lucia/src/core.dart' show debugReplaceState;
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class UndoCounter extends Store<int> with Undo<int> {
  UndoCounter() : super(0);
  void plus() => action('plus', () => set(state + 1));
}

class Mirror extends Store<int> {
  Mirror(Cell<int> source) : super(0) {
    effect(() => set(source.state * 10));
  }
}

class Named extends Store<int> {
  Named() : super(0);
  void plus() => set(state + 1);
  void other() => set(state + 1);
  void throwing() => action('boom', () => throw StateError('in body'));
  Future<void> throwingLater() => action('boomLater', () async {
    await flush();
    throw StateError('later');
  });
  void updateInAction() =>
      action('wrap', () => update((_) => throw StateError('in update')));
  void nested() => action('outer', () => action('inner', throwing));
  Future<void> taskInAction() => action('outer', () async {
    await flush();
    await restartable(taskInAction, () async {
      await flush();
      set(state + 1);
    });
  });
}

class Tracked extends Store<int> {
  Tracked() : super(0);
  int readies = 0;
  @override
  void onReady() => readies++;
}

void main() {
  late RecordingObserver observer;
  var notified = 0;
  void count() => notified++;

  setUp(() {
    notified = 0;
    observer = RecordingObserver();
  });

  tearDown(() {
    Lucia.observer = null;
    Lucia.log = null;
    Lucia.actionRule = ActionRule.optional;
    StoreRef.resetAll();
  });

  /// Runs [body] twice: once on the fast path (nothing reporting) and once
  /// with an observer (slow path, copies taken).
  void bothPaths(String name, void Function() body, {String? skip}) {
    test('$name (fast path)', body, skip: skip);
    test('$name (reporting)', () {
      Lucia.observer = observer;
      body();
    }, skip: skip);
  }

  group('ListCell: invalid arguments throw like List, without a change', () {
    bothPaths('out-of-range indices and ranges', () {
      final items = ListCell<int>([1, 2, 3])..addListener(count);
      final plain = [1, 2, 3];
      final calls = <String, void Function(List<int>)>{
        '[]=': (l) => l[3] = 9,
        '[]= negative': (l) => l[-1] = 9,
        'insert': (l) => l.insert(4, 9),
        'insert negative': (l) => l.insert(-1, 9),
        'insertAll': (l) => l.insertAll(4, [9]),
        'setAll': (l) => l.setAll(3, [9]),
        'setAll overflow': (l) => l.setAll(2, [9, 9]),
        'setRange': (l) => l.setRange(2, 4, [9, 9]),
        'setRange start>end': (l) => l.setRange(2, 1, [9]),
        'setRange too few': (l) => l.setRange(0, 3, [9]),
        'fillRange': (l) => l.fillRange(0, 4, 9),
        'replaceRange': (l) => l.replaceRange(2, 5, [9]),
        'removeRange': (l) => l.removeRange(-1, 1),
        'removeAt': (l) => l.removeAt(3),
        'removeAt negative': (l) => l.removeAt(-1),
        'getRange': (l) => l.getRange(0, 4),
        'sublist': (l) => l.sublist(4),
      };
      calls.forEach((name, call) {
        Object? plainError;
        try {
          call(plain);
        } catch (e) {
          plainError = e;
        }
        expect(plainError, isNotNull, reason: 'plain List throws for $name');
        expect(
          () => call(items),
          throwsA(
            isA<Object>().having(
              (e) => e.runtimeType,
              'type',
              plainError.runtimeType,
            ),
          ),
          reason: name,
        );
      });
      expect(items, [1, 2, 3]);
      expect(notified, 0);
      expect(observer.transitions, isEmpty);
    });

    bothPaths('empty-list errors: removeLast, first=, last=', () {
      final items = ListCell<int>()..addListener(count);
      expect(items.removeLast, throwsA(anything));
      expect(() => items.first = 1, throwsA(anything));
      expect(() => items.last = 1, throwsA(anything));
      expect(() => items.first, throwsStateError);
      expect(() => items.single, throwsStateError);
      expect(items, isEmpty);
      expect(notified, 0);
    });

    bothPaths('growing a non-nullable list with length= throws, no change', () {
      final items = ListCell<int>([1])..addListener(count);
      expect(() => items.length = 3, throwsA(anything));
      expect(items, [1]);
      expect(notified, 0);
    });

    test('nullable list: length= grows with nulls, one change', () {
      final items = ListCell<int?>([1])..addListener(count);
      items.length = 3;
      expect(items, [1, null, null]);
      items.length = 3;
      expect(notified, 1);
    });
  });

  group('ListCell: empty ranges and no-ops notify nothing', () {
    bothPaths('empty ranges', () {
      final items = ListCell<int>([1, 2, 3])..addListener(count);
      items
        ..setRange(1, 1, const [])
        ..fillRange(2, 2, 9)
        ..replaceRange(1, 1, const [])
        ..removeRange(0, 0)
        ..insertAll(0, const [])
        ..insertAll(3, const [])
        ..addAll(const [])
        ..addAll(const <int>{}) // a non-List iterable
        ..setAll(0, const [])
        ..removeWhere((e) => e > 10)
        ..retainWhere((e) => e < 10)
        ..remove(42)
        ..remove('not even an int')
        ..[1] = 2;
      ListCell<int>([1])
        ..addListener(count)
        ..sort()
        ..shuffle();
      ListCell<int>()
        ..addListener(count)
        ..clear()
        ..sort()
        ..shuffle()
        ..length = 0;
      expect(items, [1, 2, 3]);
      expect(notified, 0);
      expect(observer.transitions, isEmpty);
    });

    test(
      'calls that keep the contents equal notify nothing (spec: "a call that '
      'changes nothing notifies nothing")',
      () {
        final items = ListCell<int>([1, 2, 3])..addListener(count);
        items.sort(); // already sorted
        items.fillRange(0, 1, 1); // same value
        items.setAll(0, [1, 2]); // same values
        items.setRange(0, 2, [1, 2]); // same values
        items.replaceRange(0, 1, [1]); // same value
        items.set([1, 2, 3]); // equal contents
        items.set(items); // itself
        expect(items, [1, 2, 3]);
        expect(notified, 0);
      },
    );

    test('set(itself) notifies nothing', () {
      final items = ListCell<int>([1, 2])..addListener(count);
      items.set(items);
      final set = SetCell<int>({1})..addListener(count);
      set.set(set);
      final map = MapCell<int, int>({1: 1})..addListener(count);
      map.set(map);
      expect(notified, 0);
    });
  });

  group('ListCell: self-referential arguments behave like List', () {
    // The argument is read as it was before the call, as List does for
    // setRange(self). (A plain growable List throws on addAll(self) and
    // insertAll(i, self) on some platforms, so the reference result is the
    // same call on a plain list with a copy of itself as the argument.)
    List<int> plainAfter(void Function(List<int>, List<int>) call) {
      final plain = [1, 2, 3];
      call(plain, List.of(plain));
      return plain;
    }

    final cases = <String, (bool, void Function(List<int>, List<int>))>{
      'addAll(self)': (false, (l, src) => l.addAll(src)),
      'insertAll(0, self)': (false, (l, src) => l.insertAll(0, src)),
      'insertAll(1, self)': (false, (l, src) => l.insertAll(1, src)),
      'setRange(1, 3, self)': (false, (l, src) => l.setRange(1, 3, src)),
      'setRange(0, 2, self, 1)': (false, (l, src) => l.setRange(0, 2, src, 1)),
      'addAll(self.state)': (true, (l, src) => l.addAll(src)),
      'insertAll(1, self.state)': (true, (l, src) => l.insertAll(1, src)),
      'setRange(1, 3, self.state)': (true, (l, src) => l.setRange(1, 3, src)),
      'setAll(1, self.state.take(2))': (
        true,
        (l, src) => l.setAll(1, src.take(2)),
      ),
      'replaceRange(0, 1, self)': (
        false,
        (l, src) => l.replaceRange(0, 1, src),
      ),
      'replaceRange(1, 2, self.state)': (
        true,
        (l, src) => l.replaceRange(1, 2, src),
      ),
    };
    cases.forEach((name, entry) {
      final (useState, call) = entry;
      for (final reporting in [false, true]) {
        test('$name${reporting ? ' (reporting)' : ''}', () {
          if (reporting) Lucia.observer = observer;
          final items = ListCell<int>([1, 2, 3])..addListener(count);
          Object? error;
          try {
            call(items, useState ? items.state : items);
          } catch (e) {
            error = e;
          }
          expect(error, isNull, reason: '$name threw $error');
          expect(items.toList(), plainAfter(call), reason: name);
          expect(notified, 1);
        });
      }
    });

    test('add/insert while iterating throws ConcurrentModificationError', () {
      final items = ListCell<int>([1, 2]);
      expect(() {
        for (final x in items) {
          items.add(x);
        }
      }, throwsConcurrentModificationError);
      final other = ListCell<int>([1, 2]);
      expect(() => other.forEach(other.add), throwsConcurrentModificationError);
    });
  });

  group('ListCell: failing callbacks', () {
    bothPaths('a comparator that throws leaves the list as it was, or '
        'notifies if it changed it', () {
      final items = ListCell<int>([5, 4, 3, 2, 1])..addListener(count);
      var compares = 0;
      expect(
        () => items.sort((a, b) {
          if (++compares > 3) throw StateError('cmp');
          return a.compareTo(b);
        }),
        throwsStateError,
      );
      final changed = !const ListEquality().equals(items.peek, [5, 4, 3, 2, 1]);
      expect(
        notified,
        changed ? 1 : 0,
        reason: 'contents now ${items.peek}; listeners must not miss it',
      );
    });

    test('removeWhere calls its test once per element, like List', () {
      final items = ListCell<int>([1, 2, 3]);
      var calls = 0;
      items.removeWhere((e) {
        calls++;
        return e == 3;
      });
      expect(calls, 3);
    });

    test('a non-deterministic removeWhere never reports a change it did not '
        'make', () {
      Lucia.observer = observer;
      final items = ListCell<int>([1, 2, 3, 4])..addListener(count);
      var call = 0;
      // True on the first call only. A pre-check pass (any, then
      // removeWhere) would see true, then remove nothing and still
      // notify; one pass removes the first element and notifies once.
      items.removeWhere((_) => call++ == 0);
      expect(call, 4);
      expect(items, [2, 3, 4]);
      expect(notified, 1);
      expect(observer.transitions, hasLength(1));
      // True on no call: nothing removed, nothing reported.
      call = 0;
      items.removeWhere((_) => call++ >= 3);
      expect(items, [2, 3, 4]);
      expect(notified, 1, reason: 'nothing was removed');
      expect(observer.transitions, hasLength(1));
    });
  });

  group('ListCell: tracking inside Derived', () {
    final reads = <String, Object? Function(ListCell<int>)>{
      'length': (l) => l.length,
      '[]': (l) => l[0],
      'first': (l) => l.first,
      'last': (l) => l.last,
      'isEmpty': (l) => l.isEmpty,
      'contains': (l) => l.contains(9),
      'indexOf': (l) => l.indexOf(9),
      'lastIndexOf': (l) => l.lastIndexOf(9),
      'elementAt': (l) => l.elementAt(0),
      'join': (l) => l.join(','),
      'where.toList': (l) => l.where((e) => e > 1).toList(),
      'map.toList': (l) => l.map((e) => e * 2).toList(),
      'fold': (l) => l.fold<int>(0, (a, b) => a + b),
      'any': (l) => l.any((e) => e == 9),
      'every': (l) => l.every((e) => e < 9),
      'reversed.toList': (l) => l.reversed.toList(),
      'sublist': (l) => l.sublist(0),
      'getRange.toList': (l) => l.getRange(0, 1).toList(),
      'toList': (l) => l.toList(),
      'toSet': (l) => l.toSet(),
      'for-in': (l) => [for (final x in l) x],
      'toString': (l) => l.toString(),
      'select': (l) => l.select((s) => s.length),
      'state.length': (l) => l.state.length,
    };
    reads.forEach((name, read) {
      test('$name subscribes', () {
        final items = ListCell<int>([1]);
        var runs = 0;
        final d = Derived(() {
          runs++;
          return read(items).toString();
        })..addListener(count);
        final first = d.state;
        final before = runs;
        items.insert(0, 9); // [9, 1]
        final next = d.state;
        expect(runs, greaterThan(before), reason: '$name did not subscribe');
        expect(
          notified,
          first == next ? 0 : 1,
          reason: '$name: one notification when the value changed',
        );
      });
    });

    test('Derived returning the live view still notifies its listeners', () {
      final items = ListCell<int>([1]);
      final view = Derived(() => items.state)..addListener(count);
      expect(view.state, [1]);
      items.add(2);
      expect(view.state, [1, 2]);
      expect(notified, 1);
    });

    test('peek does not subscribe', () {
      final items = ListCell<int>([1]);
      var runs = 0;
      final d = Derived(() {
        runs++;
        return items.peek.length;
      })..addListener(count);
      d.state;
      items.add(2);
      d.state;
      expect(runs, 1);
      expect(notified, 0);
    });

    test('batch: many changes, one notification', () {
      final items = ListCell<int>()..addListener(count);
      batch(() {
        items
          ..add(1)
          ..add(2)
          ..removeLast()
          ..[0] = 5;
      });
      expect(items, [5]);
      expect(notified, 1);
    });
  });

  group('ListCell: plain collections out, identity equality', () {
    test('toList / sublist / + / followedBy / toSet / where are detached', () {
      final items = ListCell<int>([1, 2])..addListener(count);
      final outs = <Iterable<int>>[
        items.toList(),
        items.sublist(0),
        items + [3],
        items.followedBy([3]).toList(),
        items.toSet(),
        items.where((_) => true).toList(),
        items.toList(growable: false),
      ];
      for (final out in outs) {
        expect(out, isNot(isA<ListCell<int>>()));
        expect(out, isNot(isA<Readable<Object?>>()));
      }
      (outs[0] as List<int>).add(99);
      (outs[4] as Set<int>).add(99);
      expect(items, [1, 2]);
      expect(notified, 0);
    });

    test('cast() is a live view; writes through it are one change each', () {
      final items = ListCell<num>([1, 2])..addListener(count);
      final cast = items.cast<int>();
      expect(cast, isNot(isA<Readable<Object?>>()));
      cast[0] = 5;
      expect(items, [5, 2]);
      expect(notified, 1);
    });

    test('identity equality and a hashCode stable across changes', () {
      final a = ListCell<int>([1]);
      final b = ListCell<int>([1]);
      expect(a == b, isFalse);
      final hash = a.hashCode;
      a.add(2);
      expect(a.hashCode, hash);
      final s = SetCell<int>({1});
      final sh = s.hashCode;
      s.add(2);
      expect(s.hashCode, sh);
      final m = MapCell<int, int>({1: 1});
      final mh = m.hashCode;
      m[2] = 2;
      expect(m.hashCode, mh);
      expect({a, s, m}, hasLength(3));
    });

    test('the read-only view rejects every mutation', () {
      final items = ListCell<int>([2, 1]);
      final view = items.state;
      expect(() => view.add(1), throwsUnsupportedError);
      expect(() => view[0] = 1, throwsUnsupportedError);
      expect(view.sort, throwsUnsupportedError);
      expect(view.clear, throwsUnsupportedError);
      expect(() => SetCell<int>().state.add(1), throwsUnsupportedError);
      expect(() => MapCell<int, int>().state[1] = 1, throwsUnsupportedError);
    });
  });

  group('after dispose', () {
    bothPaths('every ListCell mutator is a silent no-op; reads work', () {
      final items = ListCell<int>([3, 1, 2])..addListener(count);
      items.dispose();
      items
        ..add(4)
        ..addAll([5])
        ..insert(0, 0)
        ..insertAll(0, [0])
        ..[0] = 9
        ..setAll(0, [9])
        ..setRange(0, 1, [9])
        ..fillRange(0, 1, 9)
        ..replaceRange(0, 1, [9])
        ..removeRange(0, 1)
        ..removeWhere((_) => true)
        ..retainWhere((_) => false)
        ..sort()
        ..shuffle(Random(1))
        ..set([7])
        ..update((_) => [7])
        ..clear();
      expect(items.remove(3), isFalse);
      // Removals that return the element throw: nothing came out.
      expect(() => items.removeAt(0), throwsStateError);
      expect(items.removeLast, throwsStateError);
      expect(items, [3, 1, 2]);
      expect(items.isDisposed, isTrue);
      expect(notified, 0);
      expect(observer.transitions, isEmpty);
    });

    bothPaths('SetCell and MapCell mutators are silent no-ops', () {
      final set = SetCell<int>({1})..addListener(count);
      final map = MapCell<String, int>({'a': 1})..addListener(count);
      set.dispose();
      map.dispose();
      expect(set.add(2), isFalse);
      set
        ..addAll([3])
        ..removeAll([1])
        ..retainAll(<int>[])
        ..removeWhere((_) => true)
        ..clear()
        ..set({9});
      expect(set.remove(1), isFalse);
      map
        ..['b'] = 2
        ..addAll({'c': 3})
        ..updateAll((k, v) => v + 1)
        ..removeWhere((k, v) => true)
        ..clear()
        ..set({'z': 0});
      expect(map.putIfAbsent('d', () => 4), 4);
      expect(map.update('a', (v) => v + 1), 2);
      expect(map.remove('a'), isNull);
      expect(set, {1});
      expect(map, {'a': 1});
      expect(map.containsKey('d'), isFalse);
      expect(notified, 0);
    });
  });

  group('SetCell', () {
    bothPaths('one change per changing call; no-ops silent', () {
      final set = SetCell<int>({1, 2})..addListener(count);
      expect(set.add(1), isFalse);
      set.addAll([1, 2]);
      set.addAll(set); // itself: nothing new
      set.removeAll([7, 8]);
      set.retainAll([1, 2, 3]);
      set.removeWhere((e) => e > 5);
      expect(set.remove(9), isFalse);
      expect(notified, 0);
      set.addAll([3, 4, 3]);
      expect(notified, 1);
      set.removeAll(set.toList()); // everything
      expect(set, isEmpty);
      expect(notified, 2);
    });

    test('union / intersection / difference return plain sets', () {
      final set = SetCell<int>({1, 2});
      for (final out in [
        set.union({3}),
        set.intersection({1}),
        set.difference({1}),
        set.toSet(),
      ]) {
        expect(out, isNot(isA<Readable<Object?>>()));
      }
    });

    test('adding while iterating throws ConcurrentModificationError', () {
      final set = SetCell<int>({1, 2});
      expect(() {
        for (final x in set) {
          set.add(x + 10);
        }
      }, throwsConcurrentModificationError);
    });

    test('Derived tracks contains / lookup / length / iteration', () {
      final set = SetCell<int>();
      final d = Derived(
        () =>
            '${set.contains(1)} ${set.lookup(2)} ${set.length} '
            '${set.toList()}',
      )..addListener(count);
      expect(d.state, 'false null 0 []');
      set.add(2);
      expect(d.state, 'false 2 1 [2]');
      expect(notified, 1);
    });
  });

  group('MapCell', () {
    test('is a real Map and has the Map update, not Store.update', () {
      final map = MapCell<String, int>({'a': 1});
      expect(map, isA<Map<String, int>>());
      expect(map.update('a', (v) => v + 1), 2);
      expect(map.update('b', (v) => v, ifAbsent: () => 7), 7);
      expect(() => map.update('zz', (v) => v), throwsArgumentError);
      expect(map, {'a': 2, 'b': 7});
    });

    bothPaths('one change per changing call; no-ops silent', () {
      final map = MapCell<String, int?>({'a': 1, 'n': null})
        ..addListener(count);
      map['a'] = 1;
      map['n'] = null; // present with an equal (null) value
      map.addAll({'a': 1});
      map.addEntries([const MapEntry('a', 1)]);
      map.updateAll((k, v) => v);
      map.removeWhere((k, v) => false);
      expect(map.remove('missing'), isNull);
      expect(map.putIfAbsent('a', () => 99), 1);
      map.update('a', (v) => v);
      expect(notified, 0);
      map['x'] = null; // absent key with a null value is a change
      expect(map.containsKey('x'), isTrue);
      expect(notified, 1);
      map.addAll({'a': 2, 'b': 3});
      expect(notified, 2);
      map.updateAll((k, v) => (v ?? 0) + 1);
      expect(notified, 3);
      map.removeWhere((k, v) => k == 'x' || k == 'n');
      expect(notified, 4);
      expect(map, {'a': 3, 'b': 4});
    });

    test('addEntries with a repeated key that ends equal is a no-op', () {
      final map = MapCell<String, int>({'a': 1})..addListener(count);
      map.addEntries(const [MapEntry('a', 2), MapEntry('a', 1)]);
      expect(map, {'a': 1});
      expect(notified, 0);
    });

    test(
      'removing while iterating keys throws ConcurrentModificationError',
      () {
        final map = MapCell<int, int>({1: 1, 2: 2});
        expect(() {
          for (final k in map.keys) {
            map.remove(k);
          }
        }, throwsConcurrentModificationError);
      },
    );

    test('putIfAbsent: ifAbsent runs once, inner reads not tracked oddly', () {
      final map = MapCell<String, int>()..addListener(count);
      var calls = 0;
      expect(map.putIfAbsent('a', () => ++calls), 1);
      expect(map.putIfAbsent('a', () => ++calls), 1);
      expect(calls, 1);
      expect(notified, 1);
    });

    test('Derived tracks [] / containsKey / keys / values / entries / '
        'forEach', () {
      final map = MapCell<String, int>();
      final d = Derived(() {
        final buf = StringBuffer()
          ..write(map['a'])
          ..write(map.containsKey('b'))
          ..write(map.keys.toList())
          ..write(map.values.toList())
          ..write(map.entries.length);
        map.forEach((k, v) => buf.write('$k$v'));
        return buf.toString();
      })..addListener(count);
      final first = d.state;
      map['b'] = 2;
      expect(d.state, isNot(first));
      expect(notified, 1);
    });

    test('cast / map / Map.of return plain maps', () {
      final map = MapCell<String, int>({'a': 1});
      expect(Map.of(map), isNot(isA<Readable<Object?>>()));
      expect(map.map(MapEntry.new), isNot(isA<Readable<Object?>>()));
      expect(map.cast<String, num>(), isNot(isA<Readable<Object?>>()));
    });
  });

  group('time travel and transitions store copies', () {
    test('ListCell: jumpTo shows the past, resume shows the live list', () {
      final log = Lucia.log = TransitionLog();
      final items = ListCell<int>()..addListener(count);
      items.add(1); // 0
      items.add(2); // 1
      items.sort((a, b) => b - a); // 2
      final entries = log.entries;
      expect(entries[0].previous, isEmpty);
      expect(entries[0].next, [1]);
      expect(entries[1].next, [1, 2]);
      expect(entries[2].next, [2, 1]);
      expect(
        () => (entries[1].next! as List<int>).add(5),
        throwsUnsupportedError,
      );
      log.jumpTo(0);
      expect(items, [1]);
      // changes while traveling are ignored and silent
      final before = notified;
      items
        ..add(9)
        ..[0] = 7
        ..clear();
      // A removal that returns the element throws: nothing came out.
      expect(items.removeLast, throwsStateError);
      expect(items, [1]);
      expect(notified, before);
      log.resume();
      expect(items, [2, 1]);
      // the log still holds its copies
      expect(log.entries[1].next, [1, 2]);
    });

    test('MapCell and SetCell: past values are independent copies', () {
      final log = Lucia.log = TransitionLog();
      final map = MapCell<String, int>();
      final set = SetCell<int>();
      map['a'] = 1;
      set.add(1);
      map['a'] = 2;
      set.add(2);
      expect(log.entries.map((e) => e.next).toList(), [
        {'a': 1},
        {1},
        {'a': 2},
        {1, 2},
      ]);
      log.jumpTo(1);
      expect(map, {'a': 1});
      expect(set, {1});
      log.resume();
      expect(map, {'a': 2});
      expect(set, {1, 2});
    });

    test('a change made on the fast path before a log is set is not lost '
        'by time travel', () {
      final items = ListCell<int>([0]);
      items.add(1); // fast path, no log yet
      final log = Lucia.log = TransitionLog();
      items.add(2);
      log.jumpTo(0);
      expect(items, [0, 1, 2]);
      log.resume();
      expect(items, [0, 1, 2]);
    });

    test('toJson exports collection transitions as JSON', () {
      final log = Lucia.log = TransitionLog();
      ListCell<int>().add(1);
      MapCell<String, int>()['a'] = 1;
      SetCell<int>().add(1);
      final json = log.toJson();
      expect(json[0]['next'], [1]);
      expect(json[1]['next'], {'a': 1});
      // a Set is not JSON: falls back to its string
      expect(json[2]['next'], '{1}');
    });
  });

  group('FR-75 strict actions: edge cases', () {
    test('required: invalid-argument calls throw the argument error, not the '
        'action error', () {
      Lucia.actionRule = ActionRule.required;
      final items = ListCell<int>([1]);
      expect(() => items.setAll(5, [1]), throwsRangeError);
      expect(() => items.insert(5, 1), throwsRangeError);
      expect(() => items.removeAt(5), throwsRangeError);
    });

    test('required: no-ops outside an action do not throw', () {
      Lucia.actionRule = ActionRule.required;
      final items = ListCell<int>([1]);
      final set = SetCell<int>({1});
      final map = MapCell<String, int>({'a': 1});
      items
        ..remove(9)
        ..[0] = 1;
      set.add(1);
      map['a'] = 1;
      map.update('a', (v) => v);
      ListCell<int>().clear();
      expect(items, [1]);
    });

    test('required: every collection mutator outside an action throws and '
        'changes nothing (fast path flag honoured)', () {
      Lucia.actionRule = ActionRule.required;
      final items = ListCell<int>([2, 1])..addListener(count);
      for (final call in <void Function()>[
        () => items.add(3),
        () => items[0] = 9,
        items.removeLast,
        () => items.removeAt(0),
        items.sort,
        () => items.addAll([1]),
        items.clear,
      ]) {
        expect(call, throwsStateError);
      }
      final map = MapCell<String, int>()..addListener(count);
      expect(() => map['a'] = 1, throwsStateError);
      expect(() => map.putIfAbsent('a', () => 1), throwsStateError);
      expect(() => SetCell<int>().add(1), throwsStateError);
      expect(items, [2, 1]);
      expect(map, isEmpty);
      expect(notified, 0);
      Lucia.action('ok', () => items.add(3));
      expect(items, [2, 1, 3]);
    });

    test(
      'actionRule changes take effect on the collection fast path at once',
      () {
        final items = ListCell<int>();
        items.add(1); // optional: fast path
        Lucia.actionRule = ActionRule.required;
        expect(() => items.add(2), throwsStateError);
        Lucia.actionRule = ActionRule.optional;
        items.add(3);
        expect(items, [1, 3]);
      },
    );

    test('nested actions: the inner name is reported, outer resumes after', () {
      Lucia.observer = observer;
      Lucia.actionRule = ActionRule.required;
      final cell = Cell(0);
      Lucia.action('outer', () {
        cell.set(1);
        Lucia.action('inner', () => cell.set(2), data: 'd');
        cell.set(3);
      });
      expect(observer.methods, ['outer', 'inner', 'outer']);
      expect(observer.transitions[1].data, 'd');
    });

    test('async action: the zone carries across awaits, timers, microtasks '
        'and tasks started inside', () async {
      Lucia.observer = observer;
      Lucia.actionRule = ActionRule.required;
      final cell = Cell(0);
      await Lucia.action('async', () async {
        await flush();
        cell.set(1);
        await Future<void>.delayed(const Duration(milliseconds: 1));
        cell.set(2);
        scheduleMicrotask(() => cell.set(3));
        await flush();
        final c = Completer<void>();
        Timer(Duration.zero, () {
          cell.set(4);
          c.complete();
        });
        await c.future;
      });
      expect(cell.state, 4);
      expect(observer.methods, everyElement('async'));
      final store = Named();
      await store.taskInAction();
      expect(store.state, 1);
      expect(observer.methods.last, 'outer');
    });

    test('a change after the action future completed is outside it', () async {
      Lucia.actionRule = ActionRule.required;
      final cell = Cell(0);
      await Lucia.action('a', () async => flush());
      expect(() => cell.set(1), throwsStateError);
    });

    test('warn: one warning per store type and method, reset when the rule '
        'is set again', () {
      Lucia.captureMethodNames = true;
      final sink = MemorySink();
      Lucia.logger = Logger(level: LogLevel.warn, sinks: [sink]);
      Lucia.actionRule = ActionRule.warn;
      final a = Named();
      final b = Named();
      a
        ..plus()
        ..plus();
      b.plus();
      a.other();
      List<String> warnings() => [
        for (final r in sink.records)
          if (r.message.contains('requires changes inside a named action'))
            r.message,
      ];
      expect(warnings(), hasLength(2));
      expect(warnings()[0], contains('Named.plus'));
      expect(warnings()[1], contains('Named.other'));
      Lucia.actionRule = ActionRule.warn;
      a.plus();
      expect(warnings(), hasLength(3));
      expect(a.state, 4);
      Lucia.captureMethodNames = false;
    });

    test('exempt: undo/redo replay and effect bodies under required', () {
      Lucia.actionRule = ActionRule.required;
      final counter = UndoCounter()
        ..plus()
        ..plus();
      counter.undo();
      expect(counter.state, 1);
      counter.redo();
      expect(counter.state, 2);
      final source = Cell(1);
      final mirror = Mirror(source);
      expect(mirror.state, 10);
      Lucia.action('set', () => source.set(2));
      expect(mirror.state, 20);
    });

    test('exempt: an effect created while optional still runs after the '
        'rule becomes required', () {
      final source = Cell(1);
      final mirror = Mirror(source);
      Lucia.actionRule = ActionRule.required;
      Lucia.action('set', () => source.set(3));
      expect(mirror.state, 30);
    });

    test('exempt: debugReplaceState and time travel under required', () {
      Lucia.actionRule = ActionRule.required;
      final cell = Cell(0);
      debugReplaceState(cell, 5);
      expect(cell.state, 5);
      final items = ListCell<int>();
      debugReplaceState(items, [1, 2]);
      expect(items, [1, 2]);
      final log = Lucia.log = TransitionLog();
      Lucia.action('a', () => cell.set(6));
      Lucia.action('b', () => cell.set(7));
      log.jumpTo(0);
      expect(cell.state, 6);
      log.resume();
      expect(cell.state, 7);
    });

    test('FR-71: an error thrown in an action body is reported under the '
        'action name (sync)', () {
      Lucia.observer = observer;
      expect(Named().throwing, throwsStateError);
      expect(observer.errors.map((e) => e.$1), ['boom']);
    });

    test('FR-71: an error thrown after await in an action body is reported '
        'under the action name', () async {
      Lucia.observer = observer;
      await expectLater(Named().throwingLater(), throwsStateError);
      expect(observer.errors.map((e) => e.$1), ['boomLater']);
    });

    test('FR-71: an error already reported by update or an inner action is '
        'reported once', () {
      Lucia.observer = observer;
      expect(Named().updateInAction, throwsStateError);
      expect(observer.errors.map((e) => e.$1), ['wrap']);
      observer.errors.clear();
      expect(Named().nested, throwsStateError);
      expect(observer.errors.map((e) => e.$1), ['boom']);
    });

    test(
      'FR-71: Lucia.action outside a store reports to crash reporting',
      () async {
        final crashes = _ActionCrashes();
        Lucia.crashes = crashes;
        try {
          expect(
            () => Lucia.action('pick', () => throw StateError('x')),
            throwsStateError,
          );
          await expectLater(
            Lucia.action('later', () async {
              await flush();
              throw 'a string';
            }),
            throwsA('a string'),
          );
          expect(crashes.reasons, [
            'action.pick failed',
            'action.later failed',
          ]);
        } finally {
          Lucia.crashes = null;
        }
      },
    );

    test('Lucia.action returns the body result, sync and async', () async {
      expect(Lucia.action('x', () => 42), 42);
      expect(await Lucia.action('y', () async => 'v'), 'v');
    });
  });

  group('FR-77 AsyncCell', () {
    test('out-of-order completions: the newest call wins, older results '
        'and errors are dropped', () async {
      Lucia.observer = observer;
      final cell = AsyncCell<String>();
      final slow = Completer<String>();
      final slowFail = Completer<String>();
      final fast = Completer<String>();
      unawaited(cell.load(() => slow.future));
      unawaited(cell.load(() => slowFail.future));
      final last = cell.load(() => fast.future);
      fast.complete('fast');
      await last;
      expect(cell.state, const AsyncData('fast'));
      slow.complete('slow');
      slowFail.completeError(StateError('old'));
      await flush();
      expect(cell.state, const AsyncData('fast'));
      expect(observer.errors, isEmpty);
    });

    test('loading keeps previous data; error keeps it too', () async {
      final cell = AsyncCell<int>.data(1);
      final c = Completer<int>();
      final f = cell.load(() => c.future);
      expect(cell.state, const AsyncLoading<int>(previousData: 1));
      c.completeError(StateError('x'));
      await f;
      expect(cell.state, isA<AsyncError<int>>());
      expect(cell.state.data, 1);
      expect(cell.state.previousData, 1);
    });

    test('a fetch that throws synchronously becomes AsyncError, not a '
        'thrown error', () async {
      final cell = AsyncCell<int>();
      await cell.load(() => throw StateError('sync'));
      expect(cell.state, isA<AsyncError<int>>());
    });

    test('dispose during a pending load: no change, no error, future '
        'completes', () async {
      Lucia.observer = observer;
      final cell = AsyncCell<int>()..addListener(count);
      final c = Completer<int>();
      final f = cell.load(() => c.future);
      cell.dispose();
      c.completeError(StateError('late'));
      await f;
      expect(cell.state, isA<AsyncLoading<int>>());
      expect(observer.errors, isEmpty);
      expect(notified, 0);
    });

    test('load after dispose does nothing and never calls fetch', () async {
      final cell = AsyncCell<int>()..dispose();
      var called = false;
      await cell.load(() {
        called = true;
        return 1;
      });
      await cell.reload();
      expect(called, isFalse);
    });

    test('reload before the first load does nothing', () async {
      final cell = AsyncCell<int>.data(3)..addListener(count);
      await cell.reload();
      expect(cell.state, const AsyncData(3));
      expect(notified, 0);
    });

    test('reload repeats the last fetch, with its retry policy', () async {
      final cell = AsyncCell<int>();
      var calls = 0;
      await cell.load(() {
        calls++;
        if (calls == 2) throw StateError('once');
        return calls;
      }, retry: const RetryPolicy(times: 1, delay: Duration.zero));
      expect(cell.state, const AsyncData(1));
      await cell.reload();
      expect(calls, 3);
      expect(cell.state, const AsyncData(3));
    });

    test('retry: stays loading between attempts, then data', () async {
      final cell = AsyncCell<int>();
      final states = <Async<int>>[];
      cell.addListener(() => states.add(cell.peek));
      var calls = 0;
      await cell.load(() {
        if (++calls < 3) throw StateError('try $calls');
        return 7;
      }, retry: const RetryPolicy(times: 3, delay: Duration.zero));
      expect(calls, 3);
      expect(states, [const AsyncData(7)]);
    });

    test('retry gives up after times extra attempts', () async {
      final cell = AsyncCell<int>();
      var calls = 0;
      await cell.load(() {
        calls++;
        throw StateError('always');
      }, retry: const RetryPolicy(times: 2, delay: Duration.zero));
      expect(calls, 3);
      expect(cell.state, isA<AsyncError<int>>());
    });

    test('a newer load during a retry delay stops the retries', () async {
      final cell = AsyncCell<int>();
      var oldCalls = 0;
      final old = cell.load(() {
        oldCalls++;
        throw StateError('x');
      }, retry: const RetryPolicy(times: 5, delay: Duration(milliseconds: 5)));
      await flush();
      await cell.load(() => 2);
      await old;
      expect(oldCalls, 1);
      expect(cell.state, const AsyncData(2));
    });

    test('dispose during a retry delay stops the retries', () async {
      final cell = AsyncCell<int>();
      var calls = 0;
      final f = cell.load(() {
        calls++;
        throw StateError('x');
      }, retry: const RetryPolicy(times: 5, delay: Duration(milliseconds: 5)));
      await flush();
      cell.dispose();
      await f;
      expect(calls, 1);
    });

    test('set during a pending load wins over the older load', () async {
      final cell = AsyncCell<int>();
      final c = Completer<int>();
      final f = cell.load(() => c.future);
      cell.set(const AsyncData(99));
      c.complete(1);
      await f;
      expect(cell.state, const AsyncData(99));
    });

    test('loadDebounced: rapid calls run one fetch, the last', () async {
      final cell = AsyncCell<String>();
      final fetched = <String>[];
      Future<void> search(String q) =>
          cell.loadDebounced(const Duration(milliseconds: 10), () {
            fetched.add(q);
            return q;
          });
      final futures = [search('a'), search('ab'), search('abc')];
      await Future.wait(futures);
      expect(fetched, ['abc']);
      expect(cell.state, const AsyncData('abc'));
    });

    test('loadDebounced: a second call cancels an earlier fetch still '
        'running', () async {
      final cell = AsyncCell<String>();
      final first = Completer<String>();
      final f1 = cell.loadDebounced(Duration.zero, () => first.future);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final f2 = cell.loadDebounced(Duration.zero, () => 'second');
      await f2;
      first.complete('first');
      await f1;
      await flush();
      expect(cell.state, const AsyncData('second'));
    });

    test('loadDebounced then dispose: the fetch never runs', () async {
      final cell = AsyncCell<int>();
      var called = false;
      final f = cell.loadDebounced(const Duration(milliseconds: 5), () {
        called = true;
        return 1;
      });
      cell.dispose();
      await f;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(called, isFalse);
    });

    test('reload after loadDebounced repeats that fetch', () async {
      final cell = AsyncCell<int>();
      var calls = 0;
      await cell.loadDebounced(Duration.zero, () => ++calls);
      await cell.reload();
      expect(calls, 2);
      expect(cell.state, const AsyncData(2));
    });

    test(
      'a direct load after a pending loadDebounced is the newest call',
      () async {
        final cell = AsyncCell<String>();
        final debounced = cell.loadDebounced(
          const Duration(milliseconds: 10),
          () => 'debounced',
        );
        await cell.load(() => 'direct');
        await debounced;
        expect(cell.state, const AsyncData('direct'));
      },
    );

    test(
      'required action rule: load inside an action works across awaits',
      () async {
        Lucia.actionRule = ActionRule.required;
        final cell = AsyncCell<int>();
        await Lucia.action(
          'load',
          () => cell.load(() async {
            await flush();
            return 5;
          }),
        );
        expect(cell.state, const AsyncData(5));
        await expectLater(cell.load(() => 6), throwsStateError);
      },
    );
  });

  group('FR-74 StoreRef / StoreFamilyRef', () {
    test('family member equality and hashCode', () {
      final a = StoreRef.family(Cell<String>.new);
      final b = StoreRef.family(Cell<String>.new);
      expect(a('x'), a('x'));
      expect(a('x').hashCode, a('x').hashCode);
      expect(a('x'), isNot(a('y')));
      expect(a('x'), isNot(b('x')), reason: 'different families');
      final plain1 = StoreRef(() => Cell(0));
      final plain2 = StoreRef(() => Cell(0));
      expect(plain1, isNot(plain2));
      expect(plain1, plain1);
    });

    test('null and record keys work', () {
      final f = StoreRef.family((String? k) => Cell('$k'));
      expect(f(null).read().state, 'null');
      expect(f(null).read(), same(f(null).read()));
      final r = StoreRef.family(((int, int) k) => Cell(k.$1 + k.$2));
      expect(r((1, 2)).read(), same(r((1, 2)).read()));
      expect(f.keys, [null]);
    });

    test('reset per key disposes; next read recreates; keys updated', () {
      final f = StoreRef.family(Cell<String>.new);
      final x = f('x').read();
      f('y').read();
      f('x').reset();
      expect(x.isDisposed, isTrue);
      expect(f.keys, ['y']);
      expect(f('x').hasInstance, isFalse);
      final x2 = f('x').read();
      expect(x2, isNot(same(x)));
      expect(x2.isDisposed, isFalse);
    });

    test('StoreRef.resetAll resets plain refs and families', () {
      final f = StoreRef.family(Cell<String>.new);
      final plain = StoreRef(() => Cell(0));
      final a = f('a').read();
      final p = plain.read();
      StoreRef.resetAll();
      expect(a.isDisposed, isTrue);
      expect(p.isDisposed, isTrue);
      expect(f.keys, isEmpty);
      expect(plain.hasInstance, isFalse);
    });

    test('a factory that throws caches nothing; the next read retries', () {
      var fail = true;
      final ref = StoreRef(() {
        if (fail) throw StateError('nope');
        return Cell(1);
      });
      expect(ref.read, throwsStateError);
      expect(ref.hasInstance, isFalse);
      fail = false;
      expect(ref.read().state, 1);
      final f = StoreRef.family((int k) {
        if (k < 0) throw ArgumentError('neg');
        return Cell(k);
      });
      expect(() => f(-1).read(), throwsArgumentError);
      expect(f.keys, isEmpty);
    });

    test(
      'onReady runs once per created instance, also after recreation',
      () async {
        final ref = StoreRef(Tracked.new);
        final first = ref.read();
        ref.read();
        await flush();
        expect(first.readies, 1);
        ref.reset();
        final second = ref.read();
        await flush();
        expect(second.readies, 1);
        expect(first.readies, 1);
      },
    );

    test(
      'autoDispose: read with no listener is disposed after a microtask',
      () async {
        final ref = StoreRef(() => Cell(0), autoDispose: true);
        final a = ref.read();
        expect(a.isDisposed, isFalse);
        await flush();
        expect(a.isDisposed, isTrue);
        expect(ref.hasInstance, isFalse);
        final b = ref.read();
        expect(b, isNot(same(a)));
        expect(b.isDisposed, isFalse);
      },
    );

    test('autoDispose: kept while listened (listener, Derived, Effect), '
        'released after the last one leaves', () async {
      final ref = StoreRef(() => Cell(0), autoDispose: true);
      final a = ref.read()..addListener(count);
      await flush();
      expect(a.isDisposed, isFalse);
      final d = Derived(() => ref.read().state)..addListener(count);
      d.state;
      final e = Effect(() => ref.read().state);
      a.removeListener(count);
      await flush();
      expect(a.isDisposed, isFalse, reason: 'Derived and Effect still read');
      d.removeListener(count);
      d.dispose();
      await flush();
      expect(a.isDisposed, isFalse, reason: 'Effect still reads');
      e.dispose();
      await flush();
      expect(a.isDisposed, isTrue);
    });

    test(
      'autoDispose: unlisten then relisten in the same turn keeps it',
      () async {
        final ref = StoreRef(() => Cell(0), autoDispose: true);
        final a = ref.read()..addListener(count);
        await flush();
        a
          ..removeListener(count)
          ..addListener(count);
        await flush();
        expect(a.isDisposed, isFalse);
        expect(ref.read(), same(a));
      },
    );

    test('autoDispose family: members released independently', () async {
      final f = StoreRef.family(Cell<String>.new, autoDispose: true);
      final a = f('a').read()..addListener(count);
      final b = f('b').read();
      await flush();
      expect(a.isDisposed, isFalse);
      expect(b.isDisposed, isTrue);
      expect(f.keys, ['a']);
      a.removeListener(count);
      await flush();
      expect(a.isDisposed, isTrue);
      expect(f.keys, isEmpty);
    });

    test('a stale autoDispose check of an old instance does not reset the '
        'new one', () async {
      final ref = StoreRef(() => Cell(0), autoDispose: true);
      final a = ref.read();
      ref.reset(); // a disposed; its check is still queued
      final b = ref.read()..addListener(count);
      await flush();
      expect(a.isDisposed, isTrue);
      expect(b.isDisposed, isFalse);
      expect(ref.read(), same(b));
    });

    test('an app-wide instance disposed directly is not handed out again', () {
      final ref = StoreRef(() => Cell(0));
      ref.read().dispose();
      expect(ref.read().isDisposed, isFalse);
      final f = StoreRef.family(Cell<int>.new);
      f(1).read().dispose();
      expect(f(1).read().isDisposed, isFalse);
    });

    test('collections and AsyncCell work as StoreRef targets', () async {
      final list = StoreRef(ListCell<int>.new, autoDispose: true);
      final l = list.read()..addListener(count);
      l.add(1);
      await flush();
      expect(l.isDisposed, isFalse);
      final async = StoreRef.family((int id) => AsyncCell<int>());
      await async(1).read().load(() => 1);
      expect(async(1).read().state, const AsyncData(1));
    });
  });
}

/// Minimal list equality, so the test needs no package:collection import.
class ListEquality {
  const ListEquality();
  bool equals(List<Object?> a, List<Object?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _ActionCrashes extends CrashReporter {
  final reasons = <String?>[];
  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) => reasons.add(reason);
}
