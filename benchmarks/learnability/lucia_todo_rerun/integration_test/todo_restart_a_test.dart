// The todo app has no storage line: its PersistedCell (lifetime done count)
// must save through Lucia's default storage and survive a new process.
// Part A marks an item done; todo_restart_b_test.dart, run next as its own
// `flutter test`, checks the count came back.
//
// Inside a test body Lucia gives each test an in-memory storage (it looks
// for the test zone, and the app's frames run in it here), so the first
// saved value is read once in the root zone, as in an app on a phone:
// Lucia then opens its default storage itself and keeps it, and the app,
// which has no storage line, saves there.
import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_todo_rerun/main.dart' as app;
import 'package:material_ui/material_ui.dart';

Future<void> settle(WidgetTester t, [int ms = 600]) async {
  await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await t.pump();
}

int badge(WidgetTester t) => int.parse(
  (t.widget<Text>(find.descendant(of: find.byKey(const Key('doneBadge')), matching: find.byType(Text)).first)).data!,
);

/// Lets Lucia pick its default storage as in a running app (root zone).
void openDefaultStorageAsInApp() {
  Zone.root.run(() => PersistedCell<int>('e2e.opened', 0).value);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('A: mark one done; the count is saved', (t) async {
    openDefaultStorageAsInApp();
    Zone.root.run(app.main);
    await settle(t, 1500);
    expect(Lucia.storage, isA<FileStorage>(), reason: 'default storage opened by itself');
    final before = badge(t);
    await t.enterText(find.byKey(const Key('input')), 'survive a restart');
    await t.tap(find.byKey(const Key('add')));
    await settle(t);
    await t.tap(find.byType(Checkbox).last);
    await settle(t);
    expect(badge(t), before + 1);
    await settle(t, 2000); // the file write is in the background
    debugPrint('TODO_A done=${before + 1}');
  });
}
