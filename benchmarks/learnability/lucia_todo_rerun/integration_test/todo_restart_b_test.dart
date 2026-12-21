// Part B (after todo_restart_a_test.dart on the same device): a new process.
import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_todo_rerun/main.dart' as app;
import 'package:material_ui/material_ui.dart' show debugPrint;

import 'todo_restart_a_test.dart' show badge, openDefaultStorageAsInApp, settle;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('B: the done count came back from disk', (t) async {
    openDefaultStorageAsInApp();
    Zone.root.run(app.main);
    await settle(t, 1500);
    expect(Lucia.storage, isA<FileStorage>());
    expect(badge(t), greaterThan(0), reason: 'saved by run A');
    debugPrint('TODO_B done=${badge(t)}');
  });
}
