import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/connection.dart';
import 'package:lucia_devtools_extension/src/model.dart';
import 'package:lucia_devtools_extension/src/panel.dart';
import 'package:lucia_devtools_extension/src/ui/theme.dart';
import 'package:lucia_devtools_extension/src/ui/widgets.dart';

class SlowApp implements LuciaConnection {
  Completer<StoreList>? slow;
  int storeCalls = 0;
  @override
  final ValueNotifier<LinkStatus> status = ValueNotifier(LinkStatus.connected);
  final _c = StreamController<void>.broadcast();
  void changed() => _c.add(null);
  @override
  Stream<void> get changes => _c.stream;
  @override
  Future<StoreList> stores() {
    storeCalls++;
    if (storeCalls == 1) return Future.value(const StoreList([]));
    return (slow = Completer<StoreList>()).future;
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
  Future<QueryList> queries() async => const QueryList([]);
  @override
  Future<QueryList> queryAction(QueryAction a, {int? query, int? cell}) async =>
      const QueryList([]);
  @override
  Future<SyncList> syncQueues() async => const SyncList([]);
  @override
  Future<SyncList> syncAction(SyncAction a, int q) async => const SyncList([]);
}

void main() {
  testWidgets(
    'a superseded stores refresh failing late shows no error on the Queries tab',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1400, 800));
      final app = SlowApp();
      await t.pumpWidget(
        LuciaFrame(
          colors: LuciaColors.light,
          child: LuciaPanel(connection: app, now: DateTime.now),
        ),
      );
      await t.pumpAndSettle();
      app.changed(); // a change: stores refresh starts, slow
      await t.pump(const Duration(milliseconds: 150));
      expect(app.slow, isNotNull);
      await t.tap(find.textContaining('Queries').first);
      await t.pumpAndSettle();
      expect(find.text('No queries yet.'), findsNothing);
      app.slow!.completeError(StateError('Listing the stores failed: boom'));
      await t.pumpAndSettle();
      final shown = find.textContaining('Listing the stores failed');
      expect(shown, findsNothing);
    },
  );
}
