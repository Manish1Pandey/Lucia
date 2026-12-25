// Regression tests for the sweep-4 core fixes: a cancelled restartable
// load no longer lands over a newer plain set, SyncQueue.add from a
// cancelled run still saves the job, select() follows a source whose read
// (or the selector) throws, until() lets go of sources it no longer reads,
// and DerivedStore.stream / addListener hear changes before any read.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

class _Search extends AsyncStore<String> {
  Future<void> search(String q) => restartable(search, () async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (q.isEmpty) {
      set(const AsyncData(''));
      return;
    }
    await load(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return 'results for $q';
    });
  });
}

class _Screen extends Store<int> {
  _Screen(this.q) : super(0);
  final SyncQueue q;
  final gate = Completer<void>();
  Future<void> like() => restartable(like, () async {
    await gate.future;
    await q.add('like', 'p1');
  });
}

class _Cart extends Store<int> {
  _Cart(this.user) : super(0);
  final String user;
}

void main() {
  test('a cancelled restartable load does not overwrite a newer set', () async {
    final s = _Search();
    unawaited(s.search('a'));
    await Future<void>.delayed(const Duration(milliseconds: 15));
    unawaited(s.search(''));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(s.peek, isA<AsyncData<String>>());
    expect(s.peek.data, '');
    s.dispose();
  });

  test('SyncQueue.add from a cancelled store run still saves the job',
      () async {
    final storage = MemoryStorage();
    final q = SyncQueue(
      storage: storage,
      handlers: {'like': (_) {}},
      online: Cell(false),
    );
    final s = _Screen(q);
    final f = s.like();
    s.dispose();
    s.gate.complete();
    await f.catchError((_) {});
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(q.peek, hasLength(1));
    expect(storage.read('lucia.syncQueue')! as List, hasLength(1));
    q.dispose();
  });

  group('select() follows the source when the read throws', () {
    test('Source', () {
      var fail = true;
      void Function()? ping;
      final src = Source<int>(
        read: () {
          if (fail) throw StateError('down');
          return 2;
        },
        subscribe: (changed) {
          ping = changed;
          return () => ping = null;
        },
      );
      var runs = 0;
      Object? last;
      final e = Effect(() {
        runs++;
        try {
          last = src.select((x) => x * 10);
        } catch (_) {
          last = 'err';
        }
      });
      expect(ping, isNotNull);
      fail = false;
      ping!();
      expect(runs, 2);
      expect(last, 20);
      e.dispose();
    });

    test('DerivedStore', () {
      final input = Cell(0);
      final ds = DerivedStore<List<int>>(() {
        if (input.state == 0) throw StateError('bad');
        return [input.state];
      });
      var runs = 0;
      Object? last;
      final e = Effect(() {
        runs++;
        try {
          last = ds.select((x) => x.first);
        } catch (_) {
          last = 'err';
        }
      });
      input.set(5);
      expect(runs, 2);
      expect(last, 5);
      e.dispose();
    });

    test('Derived', () {
      final input = Cell(0);
      final d = Derived(() {
        if (input.state == 0) throw StateError('bad');
        return input.state;
      });
      Object? last;
      final e = Effect(() {
        try {
          last = d.select((x) => x + 1);
        } catch (_) {
          last = 'err';
        }
      });
      expect(last, 'err');
      input.set(5);
      expect(last, 6);
      e.dispose();
    });

    test('selector that throws on the current value', () {
      final list = Cell<List<int>>(const []);
      Object? last;
      final e = Effect(() {
        try {
          last = list.select((x) => x.first);
        } catch (_) {
          last = 'err';
        }
      });
      expect(last, 'err');
      list.set(const [7]);
      expect(last, 7);
      e.dispose();
    });

    test('lean cell with a selector that throws', () {
      final n = LeanIntCell(0);
      Object? last;
      final e = Effect(() {
        try {
          last = n.select((x) => x == 0 ? throw StateError('zero') : x);
        } catch (_) {
          last = 'err';
        }
      });
      expect(last, 'err');
      n.set(3);
      expect(last, 3);
      e.dispose();
    });
  });

  test('until() ignores the disposal of a source it no longer reads',
      () async {
    final flag = Cell(false);
    final a = Cell(0);
    final b = Cell(0);
    final f = Lucia.until(() => flag.state ? a.state > 0 : b.state > 0);
    flag.set(true);
    b.dispose();
    a.set(1);
    await expectLater(f, completes);
  });

  group('DerivedStore before any read', () {
    test('stream emits each change', () async {
      final auth = Cell('ana');
      final ds = DerivedStore(() => _Cart(auth.state));
      final users = <String>[];
      final sub = ds.stream.listen((c) => users.add(c.user));
      await Future<void>.delayed(Duration.zero);
      auth.set('ben');
      await Future<void>.delayed(Duration.zero);
      auth.set('cy');
      await Future<void>.delayed(Duration.zero);
      expect(users, ['ben', 'cy']);
      await sub.cancel();
      ds.dispose();
    });

    test('a plain listener hears every change', () {
      final auth = Cell('ana');
      var made = 0;
      final ds = DerivedStore(() {
        made++;
        return _Cart(auth.state);
      });
      var calls = 0;
      ds.addListener(() => calls++);
      auth.set('ben');
      auth.set('cy');
      auth.set('dan');
      expect(calls, 3);
      expect(ds.peek.user, 'dan');
      expect(made, 4);
      ds.dispose();
    });
  });
}
