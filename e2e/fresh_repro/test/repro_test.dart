import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

void main() {
  test('R1 SyncQueue.clear() while a job is in flight and then fails', () async {
    final gate = Completer<void>();
    final q = SyncQueue(
      storage: MemoryStorage(),
      retryDelay: const Duration(hours: 1),
      handlers: {
        'job': (_) async {
          await gate.future;
          throw StateError('server said no');
        },
      },
    );
    unawaited(q.add('job', 1));
    await Future<void>.delayed(Duration.zero);
    await q.clear();
    expect(q.state, isEmpty, reason: 'cleared');
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    print('R1 after failure: waiting=${q.state} failed=${q.failed.peek}');
    expect(q.state, isEmpty, reason: 'a cleared job must not come back');
    q.dispose();
  });

  testWidgets('R2 React keeps following the old store after watch changes',
      (tester) async {
    final a = 0.cell;
    final b = 0.cell;
    final fired = <int>[];
    Widget build(Cell<int> c) => Directionality(
          textDirection: TextDirection.ltr,
          child: React<int>(
            watch: (_) => c.value,
            then: (_, v) => fired.add(v),
            child: const SizedBox(),
          ),
        );
    await tester.pumpWidget(build(a));
    await tester.pumpWidget(build(b));
    b.value = 5;
    await tester.pump();
    print('R2 fired after b changed: $fired');
    expect(fired, [5], reason: 'React now watches b');
  });

  testWidgets('R3 guide PagedCell example: failed later page never shows Retry',
      (tester) async {
    var calls = 0;
    final posts = PagedCell<int, String>((page) async {
      calls++;
      if (page == 2) throw StateError('offline');
      return PageResult(List.generate(3, (i) => 'p$page-$i'), next: page + 1);
    }, first: 1);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Watch((_) => ListView.builder(
            itemCount: posts.items.length + 1,
            itemBuilder: (_, i) {
              if (i == posts.items.length) {
                if (posts.moreError != null) return const Text('Retry');
                return Text(posts.hasMore ? 'Loading...' : 'The end');
              }
              posts.loadMoreNear(i);
              return Text(posts.items[i]);
            },
          )),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    print('R3 calls=$calls moreError=${posts.moreError} '
        'retry=${find.text('Retry').evaluate().length} '
        'loading=${find.text('Loading...').evaluate().length}');
    expect(posts.moreError, isNotNull);
    expect(find.text('Retry'), findsOneWidget);
    posts.dispose();
  });

  test('R4 PagedCell: refresh during loadMore, next loadMore fetches nothing',
      () async {
    final slow = Completer<void>();
    final asked = <int>[];
    final posts = PagedCell<int, String>((page) async {
      asked.add(page);
      if (page == 2 && !slow.isCompleted && asked.where((p) => p == 2).length == 1) {
        await slow.future;
      }
      return PageResult(['p$page'], next: page + 1);
    }, first: 1);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    unawaited(posts.loadMore()); // page 2, hangs
    await Future<void>.delayed(Duration.zero);
    await posts.refresh(); // page 1 again
    expect(posts.loadingMore, isFalse);
    await posts.loadMore(); // should fetch page 2 again
    print('R4 asked=$asked items=${posts.items}');
    expect(posts.items, ['p1', 'p2']);
    slow.complete();
    posts.dispose();
  });

  testWidgets('R5 droppable error is rethrown to an un-awaited onTap',
      (tester) async {
    final s = _Submit();
    await s.submitIgnored();
  });
}

class _Submit extends Store<int> {
  _Submit() : super(0);
  Future<void> submit() => droppable(submit, () async {
        throw StateError('server down');
      });
  Future<void> submitIgnored() async {
    submit(); // what onTap: store.submit does
    await Future<void>.delayed(Duration.zero);
  }
}
