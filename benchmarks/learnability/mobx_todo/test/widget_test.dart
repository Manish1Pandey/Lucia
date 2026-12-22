import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx_todo/main.dart';
import 'package:mobx_todo/todo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('add, toggle, filter, badge and sync retry', (tester) async {
    var calls = 0;
    Future<void> syncer() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (++calls == 1) throw Exception('offline');
    }

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(TodoApp(store: TodoStore(syncer: syncer, prefs: prefs)));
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
