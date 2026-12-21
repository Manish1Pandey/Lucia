// Fixes from FRESH_REVIEW.md: SyncQueue.clear() during a send (A1),
// PagedCell reads followed through `state` (A4), PagedCell.refresh()
// during loadMore() (A5).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  group('SyncQueue.clear() while a job is being sent', () {
    for (final fails in [true, false]) {
      test(
        'the job never comes back (handler ${fails ? 'fails' : 'works'})',
        () async {
          final gate = Completer<void>();
          var calls = 0;
          final q = SyncQueue(
            storage: MemoryStorage(),
            retryDelay: const Duration(milliseconds: 1),
            maxAttempts: 1,
            handlers: {
              'job': (_) async {
                calls++;
                if (calls > 1) return;
                await gate.future;
                if (fails) throw StateError('server said no');
              },
            },
          );
          addTearDown(q.dispose);
          unawaited(q.add('job', 1));
          await Future<void>.delayed(Duration.zero);
          await q.clear();
          gate.complete();
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(q.state, isEmpty);
          expect(q.failed.peek, isEmpty);
          expect(q.isSyncing.peek, isFalse);
          expect(calls, 1);
          expect(q.storage.read(q.key), isEmpty);
          // The queue still works.
          await q.add('job', 2);
          await q.flush();
          expect(calls, 2);
          expect(q.state, isEmpty);
        },
      );
    }

    test('a job added after clear() is still sent', () async {
      final gate = Completer<void>();
      final sent = <Object?>[];
      final q = SyncQueue(
        storage: MemoryStorage(),
        retryDelay: const Duration(hours: 1),
        handlers: {
          'job': (data) async {
            if (data == 1) {
              await gate.future;
              throw StateError('no');
            }
            sent.add(data);
          },
        },
      );
      addTearDown(q.dispose);
      unawaited(q.add('job', 1));
      await Future<void>.delayed(Duration.zero);
      await q.clear();
      unawaited(q.add('job', 2));
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sent, [2]);
      expect(q.state, isEmpty);
    });
  });

  group('PagedCell', () {
    test('reading state follows hasMore, loadingMore and moreError', () async {
      final posts = PagedCell<int, String>((page) async {
        if (page == 2) throw StateError('offline');
        return PageResult(['p$page'], next: page + 1);
      }, first: 1);
      addTearDown(posts.dispose);
      await Future<void>.delayed(Duration.zero);
      final seen = <String>[];
      final stop = Effect(() {
        posts.items;
        seen.add('${posts.loadingMore}/${posts.moreError != null}');
      });
      addTearDown(stop.dispose);
      seen.clear();
      await posts.loadMore();
      await Future<void>.delayed(Duration.zero);
      expect(posts.moreError, isNotNull);
      expect(seen, contains('false/true'), reason: '$seen');
    });

    test('refresh() during loadMore(): the next loadMore() fetches', () async {
      final slow = Completer<void>();
      final asked = <int>[];
      final posts = PagedCell<int, String>((page) async {
        asked.add(page);
        if (page == 2 && asked.where((p) => p == 2).length == 1) {
          await slow.future;
        }
        return PageResult(['p$page'], next: page + 1);
      }, first: 1);
      addTearDown(posts.dispose);
      await Future<void>.delayed(Duration.zero);
      unawaited(posts.loadMore()); // page 2, hangs
      await Future<void>.delayed(Duration.zero);
      expect(posts.loadingMore, isTrue);
      await posts.refresh();
      expect(posts.loadingMore, isFalse);
      await posts.loadMore().timeout(const Duration(seconds: 5));
      expect(asked, [1, 2, 1, 2]);
      expect(posts.items, ['p1', 'p2']);
      slow.complete();
      await Future<void>.delayed(Duration.zero);
      expect(posts.items, ['p1', 'p2'], reason: 'the old page is dropped');
      expect(posts.loadingMore, isFalse);
    });
  });
}
