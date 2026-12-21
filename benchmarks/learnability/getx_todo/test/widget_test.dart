import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:getx_todo/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() async {
    // GetStorage always asks path_provider for a folder, which tests lack.
    final dir = Directory.systemTemp.createTempSync().path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir);
    await GetStorage.init();
    await GetStorage().erase();
  });
  tearDown(Get.reset);

  testWidgets('add, toggle, filter, badge and sync retry', (tester) async {
    var calls = 0;
    Future<void> syncer() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (++calls == 1) throw Exception('offline');
    }

    await tester.pumpWidget(TodoApp(syncer: syncer));
    await tester.enterText(find.byKey(const Key('input')), 'milk');
    await tester.tap(find.byKey(const Key('add')));
    await tester.enterText(find.byKey(const Key('input')), 'eggs');
    await tester.tap(find.byKey(const Key('add')));
    await tester.pump();
    expect(find.text('milk'), findsOneWidget);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.descendant(of: find.byKey(const Key('doneBadge')), matching: find.text('1')),
        findsOneWidget);

    await tester.tap(find.text('active'));
    await tester.pump();
    expect(find.text('milk'), findsNothing);
    expect(find.text('eggs'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete));
    await tester.pump();
    expect(find.text('eggs'), findsNothing);

    await tester.tap(find.byKey(const Key('sync')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const Key('retry')), findsOneWidget);
    await tester.tap(find.byKey(const Key('retry')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.textContaining('Synced'), findsOneWidget);
  });
}
