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

/// Call 2 hangs until [slow] completes; every other call answers at once.
class OutOfOrderApp extends SlowApp {
  @override
  Future<StoreList> stores() {
    storeCalls++;
    if (storeCalls == 2) return (slow = Completer<StoreList>()).future;
    return Future.value(
      StoreList([StoreInfo(id: 1, type: 'Store', state: 'tick$storeCalls', label: 'tick$storeCalls')]),
    );
  }
}

/// Every stores call hangs until its completer in [calls] completes;
/// `enable` hangs until [enabling] completes.
class HeldApp extends SlowApp {
  final calls = <Completer<StoreList>>[];
  Completer<LogInfo>? enabling;
  @override
  Future<StoreList> stores() {
    storeCalls++;
    final call = Completer<StoreList>();
    calls.add(call);
    return call.future;
  }

  @override
  Future<LogInfo> enable() => (enabling = Completer<LogInfo>()).future;
}

StoreList _listing(String label) =>
    StoreList([StoreInfo(id: 1, type: 'Store', state: label, label: label)]);

void main() {
  testWidgets(
    'an older stores refresh failing after a newer one answered shows no error',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1400, 800));
      final app = OutOfOrderApp();
      await t.pumpWidget(
        LuciaFrame(
          colors: LuciaColors.light,
          child: LuciaPanel(connection: app, now: DateTime.now),
        ),
      );
      await t.pumpAndSettle();
      app.changed(); // refresh #2: slow
      await t.pump(const Duration(milliseconds: 150));
      app.changed(); // refresh #3: answers first
      await t.pump(const Duration(milliseconds: 150));
      await t.pumpAndSettle();
      expect(app.storeCalls, 3);
      expect(find.textContaining('tick3'), findsWidgets);
      app.slow!.completeError(StateError('Listing the stores failed: boom'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('error')), findsNothing);
      expect(find.textContaining('tick3'), findsWidgets);
    },
  );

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

  testWidgets(
    'an older call failing while a newer one runs keeps the progress line',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1400, 800));
      final app = HeldApp();
      await t.pumpWidget(
        LuciaFrame(
          colors: LuciaColors.light,
          child: LuciaPanel(connection: app, now: DateTime.now),
        ),
      );
      await t.pump(); // first load (#1) on its way
      app.changed(); // refresh #2, also on its way
      await t.pump(const Duration(milliseconds: 150));
      expect(app.calls, hasLength(2));
      expect(find.byType(ProgressLine), findsOneWidget);
      app.calls[0].completeError(StateError('Listing the stores failed: boom'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('error')), findsOneWidget);
      expect(find.byType(ProgressLine), findsOneWidget); // #2 still running
      app.calls[1].complete(_listing('fresh'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(ProgressLine), findsNothing);
      expect(find.byKey(const Key('error')), findsNothing);
      expect(find.textContaining('fresh'), findsWidgets);
    },
  );

  testWidgets(
    'a user action failing after a newer refresh answered still shows its error',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1400, 800));
      final app = HeldApp();
      await t.pumpWidget(
        LuciaFrame(
          colors: LuciaColors.light,
          child: LuciaPanel(connection: app, now: DateTime.now),
        ),
      );
      await t.pump();
      app.calls[0].complete(_listing('first'));
      await t.pumpAndSettle();
      await t.tap(find.text('Record changes')); // action #2: enable, held
      await t.pump();
      expect(app.enabling, isNotNull);
      app.changed(); // refresh #3 answers first
      await t.pump(const Duration(milliseconds: 150));
      app.calls.last.complete(_listing('newer'));
      await t.pumpAndSettle();
      expect(find.textContaining('newer'), findsWidgets);
      app.enabling!.completeError(StateError('Recording failed: boom'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('error')), findsOneWidget);
      expect(find.textContaining('Recording failed'), findsWidgets);
      expect(find.textContaining('newer'), findsWidgets);
    },
  );
}
