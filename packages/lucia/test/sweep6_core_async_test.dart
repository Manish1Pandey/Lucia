// Regression tests for the sweep-6 core async fixes: a load from a
// restartable run that a newer call of the same task replaced no longer
// lands (even when the state before it was loading), and loadWithProgress
// keeps reporting progress for a cancelled run whose result still lands.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

class _Search extends AsyncStore<String> {
  final List<String> seen = [];

  Future<void> search(String q) => restartable(search, () async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (q == 'bad') throw ArgumentError('bad query');
    await load(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return 'results for $q';
    });
  });

  Future<void> find(String q) => action('find', () async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (q == 'bad') throw ArgumentError('bad query');
    await load(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return 'results for $q';
    });
  }, concurrency: Concurrency.restartable);
}

final _cell = AsyncCell<String>();

class _Screen extends Store<int> {
  _Screen() : super(0);
  Future<void> upload() => restartable(
    upload,
    () => _cell.loadWithProgress((report) async {
      for (var i = 1; i <= 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        report(i / 4);
      }
      return 'done';
    }),
  );
}

void main() {
  test('a replaced restartable load does not land before the newer load',
      () async {
    final s = _Search();
    s.addListener(() => s.seen.add('${s.peek}'));
    unawaited(s.search('a'));
    await Future<void>.delayed(const Duration(milliseconds: 55));
    unawaited(s.search('ab'));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(s.seen.where((e) => e.contains('results for a)')), isEmpty);
    expect(s.peek, const AsyncData('results for ab'));
    s.dispose();
  });

  test('a replaced restartable load does not land when the newer call fails',
      () async {
    await runZonedGuarded(() async {
      final s = _Search();
      unawaited(s.search('a'));
      await Future<void>.delayed(const Duration(milliseconds: 55));
      unawaited(s.search('bad').catchError((_) {}));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(s.peek.data, isNull);
      expect(s.peek, isNot(isA<AsyncData<String>>()));
      s.dispose();
    }, (_, _) {});
  });

  test('a replaced restartable action load does not land', () async {
    await runZonedGuarded(() async {
      final s = _Search();
      unawaited(s.find('a'));
      await Future<void>.delayed(const Duration(milliseconds: 55));
      unawaited(s.find('bad').catchError((_) {}));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(s.peek.data, isNull);
      s.dispose();
    }, (_, _) {});
  });

  test('a load cancelled by dispose still lands when it was loading before',
      () async {
    final cell = AsyncCell<String>();
    final s = _Owner(cell);
    unawaited(s.go());
    await Future<void>.delayed(const Duration(milliseconds: 5));
    s.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(cell.peek, const AsyncData('x'));
  });

  test('loadWithProgress reports progress for a cancelled run that lands',
      () async {
    final states = <Async<String>>[];
    _cell.addListener(() => states.add(_cell.peek));
    final s = _Screen();
    unawaited(s.upload());
    await Future<void>.delayed(const Duration(milliseconds: 3));
    s.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final progress = [
      for (final st in states)
        if (st is AsyncLoading<String> && st.progress != null) st.progress,
    ];
    expect(progress, [0.25, 0.5, 0.75]);
    expect(_cell.peek, const AsyncData('done'));
  });
}

class _Owner extends Store<int> {
  _Owner(this.cell) : super(0);
  final AsyncCell<String> cell;
  Future<void> go() => restartable(
    go,
    () => cell.load(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return 'x';
    }),
  );
}
