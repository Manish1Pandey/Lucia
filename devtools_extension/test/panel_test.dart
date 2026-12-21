import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/connection.dart';
import 'package:lucia_devtools_extension/src/model.dart';
import 'package:lucia_devtools_extension/src/panel.dart';
import 'package:lucia_devtools_extension/src/ui/theme.dart';
import 'package:lucia_devtools_extension/src/ui/widgets.dart';

/// A fake app: two stores and a log, like `package:lucia` reports them.
class FakeApp implements LuciaConnection {
  final calls = <String>[];
  final _changes = StreamController<void>.broadcast();
  bool enabled = false;
  int? position;
  int counter = 0;
  bool failNext = false;

  final entries = <Entry>[];

  void increment() {
    entries.add(Entry(
      seq: entries.length,
      storeId: 1,
      store: 'CounterStore',
      method: 'increment',
      previous: counter,
      next: counter + 1,
      time: DateTime(2026, 12, 18, 10, 0, 0, entries.length),
    ));
    counter++;
    _changes.add(null);
  }

  LogInfo get _log => LogInfo(
        enabled: enabled,
        traveling: position != null,
        position: position,
        entries: enabled ? List.of(entries) : const [],
      );

  @override
  Stream<void> get changes => _changes.stream;

  @override
  final ValueNotifier<LinkStatus> status = ValueNotifier(LinkStatus.connected);

  @override
  Future<StoreList> stores() async {
    if (failNext) {
      failNext = false;
      throw StateError('app went away');
    }
    final shown = position == null ? counter : entries[position!].next;
    return StoreList([
      StoreInfo(id: 1, type: 'CounterStore', state: shown),
      const StoreInfo(id: 2, type: 'NameStore', state: 'ana'),
    ], complete: complete);
  }

  /// False: as for a web app, only stores made since connect are listed.
  bool complete = true;

  @override
  Future<LogInfo> log() async => _log;

  @override
  Future<LogInfo> enable() async {
    calls.add('enable');
    enabled = true;
    return _log;
  }

  @override
  Future<LogInfo> jumpTo(int index) async {
    calls.add('jumpTo $index');
    position = index;
    return _log;
  }

  @override
  Future<LogInfo> resume() async {
    calls.add('resume');
    position = null;
    return _log;
  }

  QueryList queryList = QueryList.none;
  SyncList syncList = SyncList.none;

  /// The next action fails as the app answers an unknown id.
  bool failAction = false;

  @override
  Future<QueryList> queries() async {
    calls.add('queries');
    return queryList;
  }

  @override
  Future<QueryList> queryAction(QueryAction action, {int? query, int? cell}) async {
    calls.add('${action.name} ${query ?? '-'} ${cell ?? '-'}');
    if (failAction) {
      failAction = false;
      throw StateError('ext.lucia.queryAction: Invalid argument(s): That key of user is no longer cached.');
    }
    return queryList;
  }

  @override
  Future<SyncList> syncQueues() async {
    calls.add('syncQueues');
    return syncList;
  }

  @override
  Future<SyncList> syncAction(SyncAction action, int queue) async {
    calls.add('${action.name} $queue');
    return syncList;
  }
}

Future<void> show(
  WidgetTester tester,
  FakeApp app, {
  LuciaColors colors = LuciaColors.light,
  DateTime Function()? now,
}) async {
  await tester.binding.setSurfaceSize(const Size(1400, 800));
  await tester.pumpWidget(
    LuciaFrame(colors: colors, child: LuciaPanel(connection: app, now: now ?? DateTime.now)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('FR-33 panel lists live stores and offers to record', (tester) async {
    final app = FakeApp();
    await show(tester, app);
    expect(find.text('Stores (2)'), findsOneWidget);
    expect(find.text('CounterStore'), findsOneWidget);
    expect(find.text('ana'), findsOneWidget);
    expect(find.text('Press "Record changes" to start the timeline.'), findsOneWidget);

    await tester.tap(find.text('Record changes'));
    await tester.pumpAndSettle();
    expect(app.calls, ['enable']);
    expect(find.text('No changes yet.'), findsOneWidget);
    expect(find.text('Record changes'), findsNothing);
  });

  testWidgets('FR-33 a store list that may miss stores says so (web apps)', (tester) async {
    final app = FakeApp();
    await show(tester, app);
    expect(find.text('made since DevTools connected'), findsNothing);
    app.complete = false;
    await tester.tap(find.byKey(const Key('refresh')));
    await tester.pumpAndSettle();
    expect(find.text('Stores (2)'), findsOneWidget);
    expect(find.text('made since DevTools connected'), findsOneWidget);
  });

  testWidgets('FR-33 app changes appear in the timeline (bursts refresh once)',
      (tester) async {
    final app = FakeApp()..enabled = true;
    await show(tester, app);
    app
      ..increment()
      ..increment()
      ..increment();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(find.text('Changes (3)'), findsOneWidget);
    expect(find.text('CounterStore.increment'), findsNWidgets(3));
    expect(find.text('2 -> 3'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // store state
  });

  testWidgets('FR-33 tapping a change travels there; Back to live resumes',
      (tester) async {
    final app = FakeApp()..enabled = true;
    app
      ..increment()
      ..increment();
    await show(tester, app);

    await tester.tap(find.text('#0'));
    await tester.pumpAndSettle();
    expect(app.calls, ['jumpTo 0']);
    expect(find.text('Viewing change #0: the app is paused'), findsOneWidget);
    expect(find.text('1'), findsOneWidget); // CounterStore shows its old state

    await tester.tap(find.text('Back to live'));
    await tester.pumpAndSettle();
    expect(app.calls, ['jumpTo 0', 'resume']);
    expect(find.textContaining('Viewing change'), findsNothing);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('FR-33 the slider travels through the timeline', (tester) async {
    final app = FakeApp()..enabled = true;
    for (var i = 0; i < 5; i++) {
      app.increment();
    }
    await show(tester, app);
    final slider = find.byKey(const Key('timeline'));
    expect(tester.widget<TimelineSlider>(slider).value, 4);
    await tester.drag(slider, const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(app.calls.last, 'jumpTo 0');
    expect(find.text('Viewing change #0: the app is paused'), findsOneWidget);
  });

  testWidgets('FR-33 a failed call shows the error and the panel keeps working',
      (tester) async {
    final app = FakeApp()..enabled = true;
    await show(tester, app);
    app.failNext = true;
    await tester.tap(find.byKey(const Key('refresh')));
    await tester.pumpAndSettle();
    expect(find.textContaining('app went away'), findsOneWidget);
    await tester.tap(find.byKey(const Key('refresh')));
    await tester.pumpAndSettle();
    expect(find.textContaining('app went away'), findsNothing);
  });

  testWidgets('FR-33 two stores of one type are told apart; labels win',
      (tester) async {
    final app = _TwoCells();
    await show(tester, app);
    expect(find.text('Cell<int> #a'), findsOneWidget);
    expect(find.text('Cell<int> #b'), findsOneWidget);
    expect(find.text('Cell<int> #a.set'), findsOneWidget);
    expect(find.text('total'), findsOneWidget);
    expect(find.text('total.set'), findsOneWidget);
  });

  testWidgets('FR-33 not connected: the status shows and nothing is called',
      (tester) async {
    final app = FakeApp()..enabled = true;
    app.status.value = const LinkStatus(LinkState.waiting);
    await show(tester, app);
    expect(find.text('Waiting for DevTools to connect to a running app.'), findsOneWidget);
    expect(find.text('Record changes'), findsNothing);
    expect(find.text('Stores (0)'), findsOneWidget);

    app.status.value = LinkStatus.connected;
    app.increment(); // the connection reports a change on connect
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(find.textContaining('Waiting for DevTools'), findsNothing);
    expect(find.text('Stores (2)'), findsOneWidget);

    app.status.value = const LinkStatus(LinkState.failed, 'The connection to the app was lost.');
    await tester.pump();
    expect(find.text('The connection to the app was lost.'), findsOneWidget);
    expect(find.text('Stores (0)'), findsOneWidget);
  });

  testWidgets('FR-33 dropped changes are noted; the refresh button is labelled',
      (tester) async {
    final app = _Dropped();
    await show(tester, app);
    expect(find.text('5 older dropped (keeps 2)'), findsOneWidget);
    expect(find.bySemanticsLabel('Refresh'), findsOneWidget);
  });

  test('IDE background is used only when it suits the theme', () {
    expect(LuciaColors.forTheme(dark: true, ideBackground: '#202020').surface, const Color(0xFF202020));
    expect(LuciaColors.forTheme(dark: true, ideBackground: '#ffffff').surface, LuciaColors.dark.surface);
    expect(LuciaColors.forTheme(dark: false, ideBackground: '#fafafa').surface, const Color(0xFFFAFAFA));
    expect(LuciaColors.forTheme(dark: false, ideBackground: 'zz').surface, LuciaColors.light.surface);
    expect(parseCssHexColor('%23abc'), const Color(0xFFAABBCC));
    expect(parseCssHexColor('#11223380'), const Color(0x80112233));
  });
}

class _TwoCells extends FakeApp {
  _TwoCells() {
    enabled = true;
    entries
      ..add(Entry(seq: 0, storeId: 10, store: 'Cell<int>', method: 'set', previous: 0, next: 1, time: DateTime(2026)))
      ..add(Entry(seq: 1, storeId: 12, store: 'Cell<int>', method: 'set', previous: 0, next: 2, time: DateTime(2026)));
  }

  @override
  Future<StoreList> stores() async => const StoreList([
        StoreInfo(id: 10, type: 'Cell<int>', state: 1),
        StoreInfo(id: 11, type: 'Cell<int>', state: 5),
        StoreInfo(id: 12, type: 'Cell<int>', state: 2, label: 'total'),
      ]);
}

class _Dropped extends FakeApp {
  @override
  Future<LogInfo> log() async => LogInfo(
        enabled: true,
        dropped: 5,
        limit: 2,
        entries: [
          Entry(seq: 5, storeId: 1, store: 'CounterStore', method: 'increment', previous: 4, next: 5, time: DateTime(2026)),
          Entry(seq: 6, storeId: 1, store: 'CounterStore', method: 'increment', previous: 5, next: 6, time: DateTime(2026)),
        ],
      );
}
