import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class _Page extends Store<int> {
  _Page(this.cell) : super(0);
  final AsyncCell<String> cell;
  Future<void> open(FutureOr<String> Function() f) =>
      restartable(open, () => cell.load(f));
}

class _Search extends Store<String> {
  _Search() : super('');
  Future<void> search(String q, int ms) =>
      debounced(search, const Duration(milliseconds: 10), () async {
        await Future<void>.delayed(Duration(milliseconds: ms));
        set('result $q');
      });
  void stopSearch() => cancelPending(search);

  Future<void> go(String q, int ms) => restartable(go, () async {
    await Future<void>.delayed(Duration(milliseconds: ms));
    set('go $q');
  });
  void stopGo() => cancelPending(go);
}

void main() {
  group('load cancelled in the same event its result arrives', () {
    test('sync fetch then dispose: the result lands, not loading', () async {
      final cell = AsyncCell<String>();
      final page = _Page(cell);
      unawaited(page.open(() => 'cached'));
      page.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cell.peek, const AsyncData<String>('cached'));
    });

    test('completer completed and page disposed in one callback', () async {
      final cell = AsyncCell<String>();
      final page = _Page(cell);
      final c = Completer<String>();
      unawaited(page.open(() => c.future));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      Timer(Duration.zero, () {
        c.complete('net');
        page.dispose();
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cell.peek, const AsyncData<String>('net'));
    });

    test('state before was data: it is put back', () async {
      final cell = AsyncCell<String>.data('old');
      final page = _Page(cell);
      unawaited(page.open(() => 'cached'));
      page.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cell.peek, const AsyncData<String>('old'));
    });
  });

  group('cancelPending keeps a running body attached to its key', () {
    test('debounced: the next call still cancels the running body', () async {
      final s = _Search();
      unawaited(s.search('a', 60));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      s.stopSearch();
      unawaited(s.search('b', 5));
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(s.state, 'result b');
      s.dispose();
    });

    test('restartable: the next call still cancels the running body', () async {
      final s = _Search();
      unawaited(s.go('x', 60));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      s.stopGo();
      unawaited(s.go('y', 5));
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(s.state, 'go y');
      s.dispose();
    });
  });
}
