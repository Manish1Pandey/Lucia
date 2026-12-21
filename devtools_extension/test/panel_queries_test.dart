import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/connection.dart' hide show;
import 'package:lucia_devtools_extension/src/model.dart';
import 'package:lucia_devtools_extension/src/ui/theme.dart';
import 'package:lucia_devtools_extension/src/ui/widgets.dart';

import 'panel_test.dart' show FakeApp, show;

final _at = DateTime(2026, 12, 19, 10);

QueryList _queries() => QueryList(
      [
        const QueryInfo(
          id: 5,
          type: 'CachedQuery<int, String>',
          label: 'user',
          staleAfterMs: 30000,
          keepForMs: 300000,
          cells: [
            QueryCellInfo(
              id: 9,
              key: '1',
              status: QueryStatus.fresh,
              hasData: true,
              data: 'ana',
              ageMs: 12000,
              listeners: 2,
              lastFetchMs: 180,
              fetches: 1,
            ),
            QueryCellInfo(
              id: 10,
              key: '2',
              status: QueryStatus.error,
              error: 'user 2 is gone',
              fetches: 1,
              failures: 1,
            ),
            QueryCellInfo(id: 11, key: '3', status: QueryStatus.fetching, fetchingMs: 400, listeners: 1),
          ],
        ),
        const QueryInfo(id: 6, type: 'CachedQuery<String, List<int>>', refetchEveryMs: 10000, cells: []),
      ],
      receivedAt: _at,
    );

SyncList _sync() => const SyncList([
      SyncQueueInfo(
        id: 3,
        key: 'lucia.syncQueue',
        label: 'outbox',
        syncing: true,
        online: false,
        retryWaiting: true,
        maxAttempts: 8,
        pending: [
          SyncJobInfo(id: 'a', name: 'like', data: '"p1"', attempts: 2, lastError: 'timeout'),
          SyncJobInfo(id: 'b', name: 'save', data: '{"n":1}'),
        ],
        failed: [
          SyncJobInfo(id: 'c', name: 'post', data: 'null', attempts: 8, lastError: 'server said no'),
        ],
      ),
    ]);

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.textContaining(label).first);
  await tester.pumpAndSettle();
}

/// The focus node of the row whose title is [title].
FocusNode rowFocus(WidgetTester tester, String title) => Focus.of(tester.element(find.text(title)));

void main() {
  testWidgets('FR-33 the panel has tabs; stores and changes stay the first one', (tester) async {
    final app = FakeApp();
    await show(tester, app);
    expect(find.text('Stores & changes'), findsOneWidget);
    expect(find.text('Queries'), findsOneWidget);
    expect(find.text('Sync queue'), findsOneWidget);
    expect(find.text('Stores (2)'), findsOneWidget);
    expect(app.calls, isEmpty); // queries are asked for only on their tab
  });

  testWidgets('FR-33 queries: before the app makes a CachedQuery, the tab says so', (tester) async {
    final app = FakeApp();
    await show(tester, app);
    await openTab(tester, 'Queries');
    expect(app.calls, ['queries']);
    expect(find.text('No queries yet.'), findsOneWidget);
    expect(find.textContaining('first one'), findsOneWidget);
    expect(find.text('Stores (2)'), findsNothing);
  });

  testWidgets('FR-33 queries: each key with status, data age, listeners, last fetch time and error',
      (tester) async {
    final app = FakeApp()..queryList = _queries();
    await show(tester, app, now: () => _at);
    await openTab(tester, 'Queries');
    expect(find.text('Queries (3)'), findsOneWidget); // the tab
    expect(find.text('Queries (3 keys in 2)'), findsOneWidget);
    expect(
      find.textContaining('CachedQuery<int, String> · fresh for 30 s · unused kept 5 min', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('never stale · kept until removed · polls every 10 s', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('No cached keys.'), findsOneWidget);
    expect(find.text('fresh'), findsOneWidget);
    expect(find.text('error'), findsOneWidget);
    expect(find.text('fetching'), findsOneWidget);
    expect(find.text('12 s old · 2 listeners · fetch 180 ms'), findsOneWidget);
    expect(find.text('0 listeners'), findsOneWidget);
    expect(find.text('fetching 400 ms · 1 listener'), findsOneWidget);
    expect(find.text('ana'), findsOneWidget);
    expect(find.text('user 2 is gone'), findsOneWidget);
    expect(find.text('Fetching the first data...'), findsOneWidget);
  });

  testWidgets('FR-33 queries: fresh data turns stale on screen once its time has passed', (tester) async {
    var now = _at;
    final app = FakeApp()..queryList = _queries();
    await show(tester, app, now: () => now);
    await openTab(tester, 'Queries');
    expect(find.text('fresh'), findsOneWidget);
    now = _at.add(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('32 s old · 2 listeners · fetch 180 ms'), findsOneWidget);
    expect(find.text('fresh'), findsNothing);
    expect(find.text('stale'), findsOneWidget);
  });

  testWidgets('FR-33 queries: refetch, invalidate and remove, per key and per query', (tester) async {
    final app = FakeApp()..queryList = _queries();
    await show(tester, app, now: () => _at);
    await openTab(tester, 'Queries');
    app.calls.clear();
    await tester.tap(find.text('Refetch').first);
    await tester.tap(find.text('Invalidate').at(1));
    await tester.tap(find.text('Remove').last);
    await tester.tap(find.text('Refetch all').first);
    await tester.tap(find.text('Invalidate all').first);
    await tester.tap(find.text('Remove all').first);
    await tester.tap(find.text('Remove all').last); // an empty query: off
    await tester.tap(find.text('Refetch stale'));
    await tester.pumpAndSettle();
    expect(app.calls, [
      'refetch 5 9',
      'invalidate 5 10',
      'remove 5 11',
      'refetch 5 -',
      'invalidate 5 -',
      'remove 5 -',
      'refetchStale - -',
    ]);
  });

  testWidgets('FR-33 queries: keyboard: R, I, Delete on a key; arrows move; Enter opens', (tester) async {
    final app = FakeApp()..queryList = _queries();
    await show(tester, app, now: () => _at);
    await openTab(tester, 'Queries');
    app.calls.clear();
    rowFocus(tester, '1').requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(app.calls, ['refetch 5 9', 'invalidate 5 9', 'remove 5 9']);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('user[1] · store #9 · 1 fetch · data 12 s old · last fetch took 180 ms'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(rowFocus(tester, '2').hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Error: user 2 is gone'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(rowFocus(tester, '1').hasFocus, isTrue);
  });

  testWidgets('FR-33 queries: the filter matches keys, status, data and errors; Esc clears it',
      (tester) async {
    final app = FakeApp()..queryList = _queries();
    await show(tester, app, now: () => _at);
    await openTab(tester, 'Queries');
    await tester.enterText(find.byKey(const Key('filter')), 'gone');
    await tester.pumpAndSettle();
    expect(find.text('user 2 is gone'), findsOneWidget);
    expect(find.text('ana'), findsNothing);
    await tester.enterText(find.byKey(const Key('filter')), 'fresh');
    await tester.pumpAndSettle();
    expect(find.text('ana'), findsOneWidget);
    expect(find.text('user 2 is gone'), findsNothing);
    await tester.enterText(find.byKey(const Key('filter')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No query or key matches "zzz".'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('ana'), findsOneWidget);
    expect(find.text('user 2 is gone'), findsOneWidget);
  });

  testWidgets('FR-33 sync queue: waiting and failed jobs; send now, retry and discard', (tester) async {
    final app = FakeApp();
    await show(tester, app);
    await openTab(tester, 'Sync queue');
    expect(find.text('No sync queue yet.'), findsOneWidget);

    app.syncList = _sync();
    await tester.tap(find.byKey(const Key('refresh')));
    await tester.pumpAndSettle();
    expect(find.text('Sync queue (3)'), findsOneWidget);
    expect(find.text('Sync queue (2 waiting, 1 failed)'), findsOneWidget);
    expect(find.text('outbox  (lucia.syncQueue)'), findsOneWidget);
    expect(find.text('sending'), findsOneWidget);
    expect(find.text('offline'), findsOneWidget);
    expect(find.text('retry waiting'), findsOneWidget);
    expect(find.text('Waiting (2)'), findsOneWidget);
    expect(find.text('Failed (1)'), findsOneWidget);
    expect(find.text('next'), findsOneWidget);
    expect(find.text('2 of 8 attempts'), findsOneWidget);
    expect(find.text('timeout'), findsOneWidget);
    expect(find.text('server said no'), findsOneWidget);

    await tester.tap(find.text('post'));
    await tester.pumpAndSettle();
    expect(find.text('Last error: server said no'), findsOneWidget);

    app.calls.clear();
    await tester.tap(find.text('Send now'));
    await tester.tap(find.text('Retry failed'));
    await tester.tap(find.text('Discard failed'));
    await tester.pumpAndSettle();
    expect(app.calls, ['flush 3', 'retryFailed 3', 'discardFailed 3']);

    await tester.enterText(find.byKey(const Key('filter')), 'save');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListRow, 'save'), findsOneWidget);
    expect(find.text('like'), findsNothing);
  });

  testWidgets('FR-33 stores tab: the filter narrows stores and changes; / focuses it', (tester) async {
    final app = FakeApp()..enabled = true;
    app
      ..increment()
      ..increment();
    await show(tester, app);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pump();
    final field = tester.widget<EditableText>(find.byKey(const Key('filter')));
    expect(field.focusNode.hasFocus, isTrue);

    await tester.enterText(find.byKey(const Key('filter')), 'name');
    await tester.pumpAndSettle();
    expect(find.text('Stores (1 of 2)'), findsOneWidget);
    expect(find.text('NameStore'), findsOneWidget);
    expect(find.text('CounterStore'), findsNothing);
    expect(find.text('Changes (0 of 2)'), findsOneWidget);
    expect(find.text('Nothing matches "name".'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('filter')), '1 -> 2');
    await tester.pumpAndSettle();
    expect(find.text('Changes (1 of 2)'), findsOneWidget);
    // A filtered change still jumps to its own index.
    await tester.tap(find.text('#1'));
    await tester.pumpAndSettle();
    expect(app.calls.last, 'jumpTo 1');

    await tester.tap(find.byKey(const Key('clear-filter')));
    await tester.pumpAndSettle();
    expect(find.text('Stores (2)'), findsOneWidget);
    expect(find.text('Changes (2)'), findsOneWidget);
  });

  testWidgets('FR-33 a store opens to show its whole state', (tester) async {
    final app = FakeApp();
    await show(tester, app);
    expect(find.text('store #2'), findsNothing);
    await tester.tap(find.text('NameStore'));
    await tester.pumpAndSettle();
    expect(find.text('store #2'), findsOneWidget);
    expect(find.text('ana'), findsOneWidget);
    await tester.tap(find.text('NameStore'));
    await tester.pumpAndSettle();
    expect(find.text('store #2'), findsNothing);
  });

  testWidgets('FR-33 Alt+1..3 picks a tab', (tester) async {
    final app = FakeApp();
    await show(tester, app);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(find.text('No queries yet.'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(find.text('No sync queue yet.'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(find.text('Stores (2)'), findsOneWidget);
  });

  testWidgets('FR-33 errors: readable text, copy and dismiss', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final app = FakeApp()..queryList = _queries();
    await show(tester, app, now: () => _at);
    await openTab(tester, 'Queries');
    app.failAction = true;
    await tester.tap(find.text('Refetch').first);
    await tester.pumpAndSettle();
    expect(find.text('Something went wrong'), findsOneWidget);
    expect(find.text('That key of user is no longer cached.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('copy-error')));
    await tester.pumpAndSettle();
    expect(copied, 'That key of user is no longer cached.');

    await tester.tap(find.byKey(const Key('dismiss-error')));
    await tester.pumpAndSettle();
    expect(find.text('Something went wrong'), findsNothing);
  });

  testWidgets('FR-33 not connected: query actions are off', (tester) async {
    final app = FakeApp()..queryList = _queries();
    await show(tester, app, now: () => _at);
    await openTab(tester, 'Queries');
    app.status.value = const LinkStatus(LinkState.failed, 'The connection to the app was lost.');
    await tester.pump();
    expect(find.text('No queries yet.'), findsOneWidget); // what was shown is gone
    app.calls.clear();
    await tester.tap(find.byKey(const Key('refresh')));
    await tester.pump();
    expect(app.calls, isEmpty);
  });

  testWidgets('FR-33 dark theme: status colors follow the theme', (tester) async {
    final app = FakeApp()..queryList = _queries();
    await show(tester, app, colors: LuciaColors.dark, now: () => _at);
    await openTab(tester, 'Queries');
    StatusChip chip(String label) => tester.widget<StatusChip>(find.widgetWithText(StatusChip, label));
    expect(chip('fresh').color, LuciaColors.dark.success);
    expect(chip('error').color, LuciaColors.dark.error);
    expect(chip('fetching').color, LuciaColors.dark.primary);
    expect(LuciaColors.light.success, isNot(LuciaColors.dark.success));
  });

  test('durations and errors as the panel prints them', () {
    expect(shortDuration(180), '180 ms');
    expect(shortDuration(1234), '1.2 s');
    expect(shortDuration(12000), '12 s');
    expect(shortDuration(180000), '3 min');
    expect(shortDuration(7200000), '2 h');
    expect(shortDuration(172800000), '2 d');
    expect(describeError(StateError('app went away')), 'app went away');
    expect(
      describeError(StateError('ext.lucia.syncAction: Invalid argument(s): No live SyncQueue')),
      'No live SyncQueue',
    );
    expect(describeError('plain'), 'plain');
  });
}
