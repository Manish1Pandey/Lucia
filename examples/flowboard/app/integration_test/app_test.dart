// The whole app, from the real main(), against a separately started server:
//   dart run ../server/bin/server.dart --port 8099 --db /some/temp.db
//   flutter test integration_test -d macos --dart-define=FLOWBOARD_API=http://127.0.0.1:8099
import 'package:flowboard/main.dart' as entry;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> wait(WidgetTester tester, Duration d) async {
    await tester.runAsync(() => Future<void>.delayed(d));
    await tester.pump();
  }

  Future<void> waitFor(WidgetTester tester, Finder finder, {Duration limit = const Duration(seconds: 15)}) async {
    final end = DateTime.now().add(limit);
    while (finder.evaluate().isEmpty) {
      if (DateTime.now().isAfter(end)) fail('not shown in $limit: $finder');
      await wait(tester, const Duration(milliseconds: 50));
    }
    await wait(tester, const Duration(milliseconds: 450));
  }

  Future<void> waitGone(WidgetTester tester, Finder finder, {Duration limit = const Duration(seconds: 10)}) async {
    final end = DateTime.now().add(limit);
    while (finder.evaluate().isNotEmpty) {
      if (DateTime.now().isAfter(end)) fail('still shown after $limit: $finder');
      await wait(tester, const Duration(milliseconds: 100));
    }
  }

  Future<void> tapAndWait(WidgetTester tester, Finder target, Finder then) async {
    await tester.tap(target);
    await waitFor(tester, then);
  }

  testWidgets('sign up, plan, drag, search, focus, insights, profile, sign out', (tester) async {
    await entry.main();
    await wait(tester, const Duration(seconds: 1));

    // A session left by an earlier run: sign out first.
    if (find.text('Welcome back').evaluate().isEmpty) {
      await tapAndWait(tester, find.byKey(const Key('tab-profile')), find.byKey(const Key('profile-list')));
      await tester.dragUntilVisible(find.byKey(const Key('sign-out')), find.byKey(const Key('profile-list')), const Offset(0, -200));
    await tester.ensureVisible(find.byKey(const Key('sign-out')));
      await tapAndWait(tester, find.byKey(const Key('sign-out')), find.text('Welcome back'));
    }

    final email = 'e2e-${DateTime.now().millisecondsSinceEpoch}@example.com';
    await tapAndWait(tester, find.byKey(const Key('switch-mode')), find.text('Create your account'));
    await tester.enterText(find.byKey(const Key('name')), 'Eve');
    await tester.enterText(find.byKey(const Key('email')), email);
    await tester.enterText(find.byKey(const Key('password')), 'password1');
    await tapAndWait(tester, find.byKey(const Key('submit')), find.text('Nothing planned. Add a task.'));

    // Create.
    await tapAndWait(tester, find.byKey(const Key('new-task')), find.byKey(const Key('new-title')));
    await tester.enterText(find.byKey(const Key('new-title')), 'E2E task');
    await tester.enterText(find.byKey(const Key('new-notes')), 'made by the end-to-end test');
    await tapAndWait(tester, find.byKey(const Key('create')), find.text('E2E task'));

    // Open, add a step, tick it, back.
    await tapAndWait(tester, find.text('E2E task'), find.byKey(const Key('title-field')));
    await tester.enterText(find.byKey(const Key('item-field')), 'step one');
    await tapAndWait(tester, find.byKey(const Key('add-item')), find.byKey(const Key('item-step one')));
    await tester.tap(find.byKey(const Key('item-step one')));
    await waitFor(tester, find.text('1/1'));
    await tapAndWait(tester, find.byKey(const Key('back')), find.byKey(const Key('new-task')));
    expect(find.text('1/1'), findsOneWidget);

    // Drag to Doing.
    final card = tester.getCenter(find.text('E2E task'));
    // On a phone the Doing column is only partly on screen: aim at the
    // middle of its visible part.
    final column = tester.getRect(find.byKey(const Key('column-doing')));
    final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
    final doing = column.intersect(screen).center;
    final gesture = await tester.startGesture(card);
    await wait(tester, const Duration(milliseconds: 500));
    for (var i = 1; i <= 12; i++) {
      await gesture.moveTo(Offset.lerp(card, doing, i / 12)!);
      await wait(tester, const Duration(milliseconds: 20));
    }
    await gesture.up();
    await waitFor(tester, find.text('Moved to Doing'));

    // Search and open from the result.
    await tapAndWait(tester, find.byKey(const Key('open-search')), find.byKey(const Key('search-field')));
    await tester.enterText(find.byKey(const Key('search-field')), 'end-to-end');
    await waitFor(tester, find.text('E2E task'));
    await tapAndWait(tester, find.text('E2E task'), find.byKey(const Key('title-field')));
    await tapAndWait(tester, find.byKey(const Key('back')), find.byKey(const Key('new-task')));

    // Focus: runs for real.
    await tapAndWait(tester, find.byKey(const Key('tab-focus')), find.text('25:00'));
    await tester.tap(find.byKey(const Key('focus-toggle')));
    await wait(tester, const Duration(milliseconds: 2300));
    expect(find.text('Focusing'), findsOneWidget);
    expect(find.text('25:00'), findsNothing);
    await tester.tap(find.byKey(const Key('focus-toggle')));
    await waitFor(tester, find.text('Resume'));

    // Insights.
    await tapAndWait(tester, find.byKey(const Key('tab-insights')), find.byKey(const Key('split-doing')));
    await tester.tap(find.byKey(const Key('insights-refresh')));
    await wait(tester, const Duration(milliseconds: 1500));
    expect(find.descendant(of: find.byKey(const Key('split-doing')), matching: find.text('1')), findsOneWidget);

    // Profile: rename, then sign out.
    await tapAndWait(tester, find.byKey(const Key('tab-profile')), find.byKey(const Key('rename-field')));
    await tester.enterText(find.byKey(const Key('rename-field')), 'Eve Adams');
    await tapAndWait(tester, find.byKey(const Key('rename')), find.text('Name saved'));
    expect(find.text('Eve Adams'), findsWidgets);
    // The snack bar floats over the bottom of the list; let it time out.
    await waitGone(tester, find.byType(SnackBar));
    await tester.dragUntilVisible(find.byKey(const Key('sign-out')), find.byKey(const Key('profile-list')), const Offset(0, -200));
    await tester.ensureVisible(find.byKey(const Key('sign-out')));
    await wait(tester, const Duration(milliseconds: 500));
    await tapAndWait(tester, find.byKey(const Key('sign-out')), find.text('Welcome back'));

    // Let telemetry batches (events every 5 s, logs every 15 s) reach the server.
    await wait(tester, const Duration(seconds: 17));
  });
}
