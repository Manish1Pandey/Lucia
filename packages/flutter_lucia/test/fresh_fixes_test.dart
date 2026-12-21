// Fixes from FRESH_REVIEW.md: React follows a new `watch` at once (A3);
// the guide's PagedCell list shows Retry after a failed page (A4).
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('React rebuilt with a new watch follows the new store', (
    tester,
  ) async {
    final a = Cell<int>(0);
    final b = Cell<int>(0);
    final fired = <int>[];
    Widget build(Cell<int> c) => React<int>(
      watch: (_) => c.value,
      then: (_, v) => fired.add(v),
      child: const SizedBox(),
    );
    await tester.pumpWidget(build(a));
    await tester.pumpWidget(build(b));
    expect(fired, isEmpty, reason: 'no call for the switch itself');
    b.value = 5;
    await tester.pump();
    expect(fired, [5]);
    a.value = 9;
    await tester.pump();
    expect(fired, [5], reason: 'the old store is not followed any more');
  });

  testWidgets('guide PagedCell list: a failed later page shows Retry', (
    tester,
  ) async {
    var failing = true;
    final posts = PagedCell<int, String>((page) async {
      if (page == 2 && failing) throw StateError('offline');
      return PageResult(
        List.generate(3, (i) => 'p$page-$i'),
        next: page < 2 ? page + 1 : null,
      );
    }, first: 1);
    addTearDown(posts.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Watch(
          (_) => ListView.builder(
            itemCount: posts.items.length + 1,
            itemBuilder: (_, i) {
              if (i == posts.items.length) {
                if (posts.moreError != null) {
                  return GestureDetector(
                    onTap: posts.retry,
                    child: const Text('Retry'),
                  );
                }
                return Text(posts.hasMore ? 'Loading...' : 'The end');
              }
              posts.loadMoreNear(i);
              return Text(posts.items[i]);
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(posts.moreError, isNotNull);
    expect(find.text('Retry'), findsOneWidget);
    failing = false;
    await tester.tap(find.text('Retry'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.text('p2-2'), findsOneWidget);
    expect(find.text('The end'), findsOneWidget);
  });
}
