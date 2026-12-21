// RIVAL_GAPS.md widget side: RefetchOnResume, CachedQuery/PagedCell in a
// Watch, TextCell.showError, FormCells.isDirty / markSaved.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RefetchOnResume', () {
    testWidgets('refetches followed stale cells on resume and reconnect', (
      tester,
    ) async {
      var calls = 0;
      final q = CachedQuery<int, String>((id) async => 'v${++calls}');
      addTearDown(q.dispose);
      final online = Cell(true);
      addTearDown(online.dispose);
      await tester.pumpWidget(
        RefetchOnResume(
          online: online,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Watch((_) => Text(q[1].state.data ?? '...')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('v1'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(find.text('v2'), findsOneWidget);

      online.set(false);
      await tester.pump();
      expect(calls, 2);
      online.set(true);
      await tester.pump();
      await tester.pump();
      expect(find.text('v3'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      q.dispose(); // cancels its keepFor timers before the timer check
    });
  });

  testWidgets('PagedCell in a ListView loads pages while scrolling', (
    tester,
  ) async {
    final feed = PagedCell<int, String>(
      (page) async => PageResult([
        for (var i = 0; i < 40; i++) 'p$page-$i',
      ], next: page < 4 ? page + 1 : null),
      first: 1,
    );
    addTearDown(feed.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Watch(
          (_) => ListView.builder(
            itemCount: feed.items.length,
            itemExtent: 50,
            itemBuilder: (_, i) {
              feed.loadMoreNear(i);
              return Text(feed.items[i]);
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(feed.pageCount, 1, reason: 'items near the end are not built yet');
    await tester.drag(find.byType(ListView), const Offset(0, -1300));
    await tester.pump();
    await tester.pump();
    expect(feed.pageCount, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  group('forms', () {
    test('showError without validate clears on the next edit', () {
      final email = TextCell(text: 'a@b.co');
      addTearDown(email.dispose);
      email.showError('Already used');
      expect(email.error.peek, 'Already used');
      email.showError('Still used');
      expect(email.error.peek, 'Still used');
      email.value = 'c@d.co';
      expect(email.error.peek, isNull);
      email.value = 'e@f.co';
      expect(email.error.peek, isNull);
    });

    test('showError with validate: validate decides after an edit', () {
      final email = TextCell(text: 'a@b.co', validate: Validators.email());
      addTearDown(email.dispose);
      email.showError('Already used');
      expect(email.error.peek, 'Already used');
      expect(email.isValid.state, isTrue);
      email.value = 'x@y.co';
      expect(email.error.peek, isNull);
    });

    test('isDirty follows edits; markSaved and reset', () {
      final name = TextCell(text: 'Ann');
      final city = TextCell(text: 'Pune');
      final form = FormCells([name, city]);
      addTearDown(() {
        form.dispose();
        name.dispose();
        city.dispose();
      });
      expect(form.isDirty.state, isFalse);
      city.value = 'Goa';
      expect(form.isDirty.state, isTrue);
      city.value = 'Pune';
      expect(form.isDirty.state, isFalse);
      name.value = 'Bea';
      expect(form.isDirty.state, isTrue);
      form.markSaved();
      expect(form.isDirty.state, isFalse);
      name.value = 'Cy';
      form.reset();
      expect(name.value, 'Bea');
      expect(form.isDirty.state, isFalse);
    });
  });
}
