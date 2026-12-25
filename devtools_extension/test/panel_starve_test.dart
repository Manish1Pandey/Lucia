import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/connection.dart';
import 'package:lucia_devtools_extension/src/model.dart';
import 'package:lucia_devtools_extension/src/panel.dart';
import 'package:lucia_devtools_extension/src/ui/theme.dart';
import 'package:lucia_devtools_extension/src/ui/widgets.dart';

/// An app whose stores() round trip (200 ms) is slower than its changes.
class TickerApp implements LuciaConnection {
  int calls = 0;
  Completer<QueryList>? action;
  @override
  final ValueNotifier<LinkStatus> status = ValueNotifier(LinkStatus.connected);
  final _c = StreamController<void>.broadcast();
  void changed() => _c.add(null);
  @override
  Stream<void> get changes => _c.stream;
  @override
  Future<StoreList> stores() async {
    final n = ++calls;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return StoreList([StoreInfo(id: 1, type: 'TickStore', state: 'tick$n')]);
  }

  @override
  Future<LogInfo> log() async => LogInfo.off;
  @override
  Future<LogInfo> enable() async => LogInfo.off;
  @override
  Future<LogInfo> jumpTo(int i) async => LogInfo.off;
  @override
  Future<LogInfo> resume() async => LogInfo.off;
  @override
  Future<QueryList> queries() async => const QueryList([
        QueryInfo(
          id: 1,
          type: 'CachedQuery<int, int>',
          cells: [
            QueryCellInfo(id: 2, key: '1', status: QueryStatus.fresh, hasData: true, data: '7'),
          ],
        ),
      ]);
  @override
  Future<QueryList> queryAction(QueryAction a, {int? query, int? cell}) =>
      (action = Completer<QueryList>()).future;
  @override
  Future<SyncList> syncQueues() async => const SyncList([]);
  @override
  Future<SyncList> syncAction(SyncAction a, int q) async => const SyncList([]);
}

void main() {
  testWidgets('changes faster than a round trip still show refreshes', (t) async {
    await t.binding.setSurfaceSize(const Size(1400, 800));
    final app = TickerApp();
    await t.pumpWidget(LuciaFrame(
      colors: LuciaColors.light,
      child: LuciaPanel(connection: app, now: DateTime.now),
    ));
    for (var i = 0; i < 20; i++) {
      app.changed();
      await t.pump(const Duration(milliseconds: 150));
    }
    expect(find.textContaining('TickStore'), findsWidgets);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a failed query action shows its error though a refresh overlapped',
      (t) async {
    await t.binding.setSurfaceSize(const Size(1400, 800));
    final app = TickerApp();
    await t.pumpWidget(LuciaFrame(
      colors: LuciaColors.light,
      child: LuciaPanel(connection: app, now: DateTime.now),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.textContaining('Queries').first);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Refetch all').first);
    await t.pump();
    expect(app.action, isNotNull);
    app.changed(); // a change-triggered refresh starts and answers first
    await t.pump(const Duration(milliseconds: 300));
    app.action!.completeError(StateError('Remove failed: boom'));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Remove failed'), findsWidgets);
    await t.pump(const Duration(seconds: 1));
  });
}
