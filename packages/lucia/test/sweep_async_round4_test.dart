// Regression tests for the round-4 async sweep: a load from a cancelled
// run when the state before it was loading, PersistedAsyncCell.load from a
// cancelled run, listenTo clearing a retry attempt, Source.read failing on
// a later change.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

Future<void> wait([int ms = 0]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

class _Page extends Store<int> {
  _Page(this.cell) : super(0);
  final AsyncCell<String> cell;
  Future<void> open() => restartable(
    open,
    () => cell.load(() async {
      await wait(50);
      return 'user';
    }),
  );
}

class _PersistedPage extends Store<int> {
  _PersistedPage(this.cell) : super(0);
  final PersistedAsyncCell<String> cell;
  Future<void> open() => restartable(open, () async {
    await wait(20);
    await cell.load(() async => 'from-closed-page');
  });
}

void main() {
  test('cancelled-run load over AsyncCell() (loading) lets its result land, '
      'not stuck loading', () async {
    final shared = AsyncCell<String>();
    final page = _Page(shared);
    unawaited(page.open());
    await wait(10);
    page.dispose();
    await wait(100);
    expect(shared.peek, isA<AsyncData<String>>());
    expect(shared.peek.data, 'user');
    expect(await shared.future.timeout(const Duration(seconds: 1)), 'user');
  });

  test('cancelled-run load that superseded a running load: the cell is not '
      'stuck loading', () async {
    final cell = AsyncCell<String>.data('old');
    unawaited(
      cell.load(() async {
        await wait(30);
        return 'A';
      }),
    );
    final page = _Page(cell);
    unawaited(page.open());
    await wait(5);
    page.dispose();
    await wait(100);
    expect(cell.peek, isNot(isA<AsyncLoading<String>>()));
    expect(cell.peek.data, 'user');
  });

  test('cancelled-run load over data still puts the data back', () async {
    final cell = AsyncCell<String>.data('old');
    final page = _Page(cell);
    unawaited(page.open());
    await wait(10);
    page.dispose();
    await wait(100);
    expect(cell.peek, isA<AsyncData<String>>());
    expect(cell.peek.data, 'old');
  });

  test('PersistedAsyncCell.load from a cancelled run does not change what '
      'reload repeats', () async {
    Lucia.storage = MemoryStorage();
    final cell = PersistedAsyncCell<String>('sweep4.k');
    await cell.load(() async => 'real');
    final page = _PersistedPage(cell);
    unawaited(page.open());
    page.dispose();
    await wait(50);
    expect(cell.peek.data, 'real');
    await cell.reload();
    expect(cell.peek.data, 'real');
  });

  test('listenTo clears a retry attempt of the dropped load', () async {
    final cell = AsyncCell<int>.data(1);
    unawaited(
      cell.load(
        () => throw StateError('down'),
        retry: const RetryPolicy(
          times: 3,
          delay: Duration(milliseconds: 50),
          showAttempts: true,
        ),
      ),
    );
    await wait(5);
    expect(cell.peek.isRetrying, isTrue);
    final controller = StreamController<int>();
    cell.listenTo(controller.stream);
    expect(cell.peek, isA<AsyncLoading<int>>());
    expect(cell.peek.isRetrying, isFalse);
    expect(cell.peek.data, 1);
    await wait(200);
    expect(cell.peek.isRetrying, isFalse);
    await controller.close();
    cell.dispose();
  });

  test('Source: read failing on a later change does not escape into '
      'changed; readers meet the error and hear recovery', () {
    var fail = false;
    var v = 1;
    late void Function() notify;
    final source = Source<int>(
      read: () {
        if (fail) throw StateError('gone');
        return v;
      },
      subscribe: (changed) {
        notify = changed;
        return () {};
      },
    );
    final seen = <Object>[];
    final effect = Effect(() {
      try {
        seen.add(source.state);
      } catch (_) {
        seen.add('err');
      }
    });
    expect(seen, [1]);
    v = 2;
    notify();
    expect(seen, [1, 2]);
    fail = true;
    expect(notify, returnsNormally);
    expect(seen, [1, 2, 'err']);
    fail = false;
    notify(); // same value 2 again: still heard, the reader saw an error
    expect(seen, [1, 2, 'err', 2]);
    v = 3;
    notify();
    expect(seen, [1, 2, 'err', 2, 3]);
    effect.dispose();
  });
}
