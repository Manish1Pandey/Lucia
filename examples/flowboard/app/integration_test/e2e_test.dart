// Flowboard end to end on a device: every screen, navigation with dialogs
// and sheets open, deep links, restart, offline/retry, forms, large lists,
// size/rotation, predictive back. Against a real server on a temp DB:
//   tool/e2e.sh <device> <host the device uses for this machine> integration_test/e2e_test.dart
import 'dart:async';

import 'package:flowboard/app.dart';
import 'package:flowboard/data/models.dart';
import 'package:flowboard/main.dart' as entry;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

Finder k(String key) => find.byKey(Key(key));

Future<void> step(WidgetTester t, [Duration d = const Duration(milliseconds: 50)]) async {
  await t.runAsync(() => Future<void>.delayed(d));
  await t.pump();
}

Future<void> waitFor(WidgetTester t, Finder f, {Duration limit = const Duration(seconds: 15), Duration settle = const Duration(milliseconds: 450)}) async {
  final end = DateTime.now().add(limit);
  while (f.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) fail('not shown within $limit: $f');
    await step(t);
  }
  await step(t, settle);
}

Future<void> waitGone(WidgetTester t, Finder f, {Duration limit = const Duration(seconds: 10)}) async {
  final end = DateTime.now().add(limit);
  while (f.evaluate().isNotEmpty) {
    if (DateTime.now().isAfter(end)) fail('still shown after $limit: $f');
    await step(t);
  }
  await step(t, const Duration(milliseconds: 300));
}

Future<void> until(WidgetTester t, bool Function() done, String what, {Duration limit = const Duration(seconds: 15)}) async {
  final end = DateTime.now().add(limit);
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('not true within $limit: $what');
    await step(t);
  }
}

Future<void> tap(WidgetTester t, Finder f, {Finder? then}) async {
  // A list that is still animating (undo, delete) can rebuild the target
  // between finding and tapping it: wait until it is there to tap.
  await waitFor(t, f);
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await step(t, const Duration(milliseconds: 100));
  if (then != null) await waitFor(t, then);
}

Future<void> channel(WidgetTester t, MethodChannel c, String method, [Object? args]) async {
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    c.name,
    c.codec.encodeMethodCall(MethodCall(method, args)),
    (_) {},
  );
  await step(t, const Duration(milliseconds: 100));
}

Future<void> systemBack(WidgetTester t) => channel(t, SystemChannels.navigation, 'popRoute');
Future<void> deepLink(WidgetTester t, String location) =>
    channel(t, SystemChannels.navigation, 'pushRouteInformation', {'location': location, 'state': null});
Future<void> gesture(WidgetTester t, String method, [double progress = 0]) =>
    channel(t, SystemChannels.backGesture, method, {'touchOffset': [8.0, 400.0], 'progress': progress, 'swipeEdge': 0});

bool get android => defaultTargetPlatform == TargetPlatform.android;
bool get mobile => android || defaultTargetPlatform == TargetPlatform.iOS;

/// main()'s start-up (logging, storage from disk, the app), then the widget.
Future<App> launch(WidgetTester t, {bool signedOut = true}) async {
  final app = await entry.start();
  if (signedOut && app.session.state != null) await app.session.signOut();
  await t.pumpWidget(app.widget());
  await step(t, const Duration(milliseconds: 600));
  return app;
}

/// The app process ends: tree gone, router and network closed, saves flushed.
Future<void> close(WidgetTester t, App app) async {
  await t.pumpWidget(const SizedBox());
  app.dispose();
  await step(t, const Duration(milliseconds: 900));
}

String newEmail(String tag) => 'e2e-$tag-${DateTime.now().microsecondsSinceEpoch}@example.com';

Future<void> signUp(WidgetTester t, String name, String email) async {
  await waitFor(t, find.text('Welcome back'));
  await tap(t, k('switch-mode'), then: find.text('Create your account'));
  await t.enterText(k('name'), name);
  await t.enterText(k('email'), email);
  await t.enterText(k('password'), 'password1');
  await tap(t, k('submit'), then: k('new-task'));
}

Future<void> createTask(WidgetTester t, String title, [String notes = '']) async {
  await tap(t, k('new-task'), then: k('new-title'));
  await t.enterText(k('new-title'), title);
  if (notes.isNotEmpty) await t.enterText(k('new-notes'), notes);
  await tap(t, k('create'));
  await waitGone(t, k('new-title'));
  await waitFor(t, find.text(title));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sign in and sign up: field checks, server errors, mode switch', (t) async {
    final app = await launch(t);
    await waitFor(t, find.text('Welcome back'));
    // Empty form: the field checks, nothing sent.
    await tap(t, k('submit'));
    await waitFor(t, find.text('Enter a valid email'));
    expect(find.text('At least 8 characters'), findsOneWidget);
    // Wrong password: the server's message.
    await t.enterText(k('email'), 'nobody@example.com');
    await t.enterText(k('password'), 'password1');
    await tap(t, k('submit'), then: k('auth-error'));
    expect(find.text('Wrong email or password.'), findsOneWidget);
    // Sign up; the same email again is refused.
    final email = newEmail('auth');
    await tap(t, k('switch-mode'), then: find.text('Create your account'));
    await tap(t, k('submit'));
    await waitFor(t, find.text('Enter your name'));
    await t.enterText(k('name'), 'Ana');
    await t.enterText(k('email'), email);
    await t.enterText(k('password'), 'password1');
    await tap(t, k('submit'), then: k('new-task'));
    await app.session.signOut();
    await waitFor(t, find.text('Welcome back'));
    await tap(t, k('switch-mode'), then: find.text('Create your account'));
    await t.enterText(k('name'), 'Ana again');
    await t.enterText(k('email'), email);
    await t.enterText(k('password'), 'password1');
    await tap(t, k('submit'), then: find.text('That email already has an account.'));
    // Sign in with it.
    await tap(t, k('switch-mode'), then: find.text('Welcome back'));
    await t.enterText(k('email'), email);
    await t.enterText(k('password'), 'password1');
    await tap(t, k('submit'), then: k('new-task'));
    expect(app.session.user?.name, 'Ana');
    await close(t, app);
  });

  testWidgets('board: create (with checks), open, edit, checklist, status, drag + undo, delete; back with sheet/dialog open', (t) async {
    final app = await launch(t);
    await signUp(t, 'Bo', newEmail('board'));
    // The sheet checks its title, and system back closes it.
    await tap(t, k('new-task'), then: k('new-title'));
    await tap(t, k('create'), then: find.text('Give the task a title.'));
    await systemBack(t);
    await waitGone(t, k('new-title'));
    expect(k('new-task'), findsOneWidget);
    await createTask(t, 'Write report', 'quarterly numbers');
    await createTask(t, 'Second task');

    // Open; edit title and notes (debounced saves).
    await tap(t, find.text('Write report'), then: k('title-field'));
    await t.enterText(k('title-field'), 'Write the report');
    await t.enterText(k('notes-field'), 'quarterly numbers, with charts');
    await waitFor(t, find.text('Saved'), limit: const Duration(seconds: 10));
    // Checklist: add three, tick one, swipe one away.
    for (final s in ['draft', 'review', 'send']) {
      await t.enterText(k('item-field'), s);
      await tap(t, k('add-item'), then: k('item-$s'));
    }
    await tap(t, k('item-draft'));
    final task = app.board.tasks.firstWhere((x) => x.title == 'Write the report');
    await until(t, () => app.board.tasks.firstWhere((x) => x.id == task.id).doneCount == 1, 'one item done');
    await t.drag(find.ancestor(of: k('item-review'), matching: find.byType(Dismissible)), const Offset(-500, 0));
    await waitGone(t, k('item-review'));
    // Status chips.
    await tap(t, k('status-doing'));
    await until(t, () => app.board.tasks.firstWhere((x) => x.id == task.id).status == Status.doing, 'status doing');
    // The delete dialog (a dialog screen): system back closes only it.
    await tap(t, k('delete-task'), then: k('confirm-delete'));
    await systemBack(t);
    await waitGone(t, k('confirm-delete'));
    expect(k('title-field'), findsOneWidget);
    await tap(t, k('back'), then: k('new-task'));
    expect(find.text('Write the report'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);

    // Drag "Second task" to Done; the snack bar sits above the tab bar; Undo.
    // On a phone Done is off screen (and not built yet): holding the card
    // at the right edge scrolls the board until Done shows.
    final card = t.getCenter(find.text('Second task'));
    final screen = Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;
    final g = await t.startGesture(card);
    await step(t, const Duration(milliseconds: 500));
    var at = card;
    Future<void> glide(Offset to) async {
      final from = at;
      for (var i = 1; i <= 15; i++) {
        await g.moveTo(at = Offset.lerp(from, to, i / 15)!);
        await step(t, const Duration(milliseconds: 20));
      }
    }
    bool doneShown() {
      if (k('column-done').evaluate().isEmpty) return false;
      final r = t.getRect(k('column-done')).intersect(screen);
      return r.width > 120;
    }
    if (!doneShown()) {
      await glide(Offset(screen.width - 20, card.dy));
      final end = DateTime.now().add(const Duration(seconds: 10));
      while (!doneShown()) {
        if (DateTime.now().isAfter(end)) fail('the board did not scroll to Done');
        await g.moveTo(at = at + const Offset(0, 1));
        await step(t, const Duration(milliseconds: 100));
      }
    }
    await glide(t.getRect(k('column-done')).intersect(screen).center);
    await g.up();
    await waitFor(t, find.text('Moved to Done'));
    final snack = t.getRect(find.text('Moved to Done'));
    final bar = t.getRect(k('tab-board'));
    expect(snack.bottom, lessThanOrEqualTo(bar.top), reason: 'snack $snack over tab bar $bar');
    await tap(t, find.text('Undo'));
    final second = app.board.tasks.firstWhere((x) => x.title == 'Second task');
    await until(t, () => app.board.tasks.firstWhere((x) => x.id == second.id).status == Status.todo, 'undo move');

    // Delete for real from the task screen. The drag scrolled the board to
    // Done; on a narrow screen the undone card is back in To do, off-screen
    // to the left, so scroll the board back to it as a user would.
    // Look in To do only: the card leaving Done fades out for a moment.
    final inTodo = find.descendant(of: k('column-todo'), matching: find.text('Second task'));
    await t.scrollUntilVisible(
      inTodo,
      -200,
      scrollable: find.ancestor(of: k('column-done'), matching: find.byType(Scrollable)).first,
    );
    await waitFor(t, inTodo);
    await tap(t, inTodo, then: k('delete-task'));
    await tap(t, k('delete-task'), then: k('confirm-delete'));
    await tap(t, k('confirm-delete'));
    await waitFor(t, find.text('Task deleted'));
    expect(find.text('Second task'), findsNothing);
    await close(t, app);
  });

  testWidgets('search: idle, results, no match, open a result, back', (t) async {
    final app = await launch(t);
    await signUp(t, 'Cy', newEmail('search'));
    await createTask(t, 'Buy apples', 'green ones');
    await createTask(t, 'Fix bike');
    await tap(t, k('open-search'), then: k('search-field'));
    expect(find.text('Type to search titles and notes.'), findsOneWidget);
    await t.enterText(k('search-field'), 'green');
    await waitFor(t, find.text('Buy apples'));
    expect(find.text('Fix bike'), findsNothing);
    await t.enterText(k('search-field'), 'zzz-nothing');
    await waitFor(t, find.text('No tasks match "zzz-nothing".'));
    await t.enterText(k('search-field'), 'bike');
    await waitFor(t, find.text('Fix bike'));
    await tap(t, find.text('Fix bike'), then: k('title-field'));
    await systemBack(t);
    await waitFor(t, k('new-task'));
    await close(t, app);
  });

  testWidgets('focus timer runs to the end, insights count it; quick focus setting', (t) async {
    final start = await launch(t);
    await signUp(t, 'Di', newEmail('focus'));
    await close(t, start);
    // Same session, a timer whose second is 4 ms: a 5-minute session takes ~1.2 s.
    final app = App(focusSecond: const Duration(milliseconds: 4));
    await t.pumpWidget(app.widget());
    await waitFor(t, k('new-task'));
    await tap(t, k('tab-profile'), then: k('profile-list'));
    await t.dragUntilVisible(k('quick-focus'), k('profile-list'), const Offset(0, -150));
    await tap(t, k('quick-focus'));
    await until(t, () => app.settings.state.quickFocus, 'quick focus on');
    await tap(t, k('tab-focus'), then: find.text('05:00'));
    await tap(t, k('focus-toggle'));
    await until(t, () => app.insights.state.data?.focusToday == 5, 'five focus minutes saved', limit: const Duration(seconds: 20));
    await tap(t, k('tab-insights'), then: k('stat-done'));
    // Turn quick focus off again.
    await tap(t, k('tab-profile'), then: k('profile-list'));
    await t.dragUntilVisible(k('quick-focus'), k('profile-list'), const Offset(0, -150));
    await tap(t, k('quick-focus'));
    await until(t, () => !app.settings.state.quickFocus, 'quick focus off');
    await close(t, app);
  });

  testWidgets('deep links, guard on sign-out, restart keeps session, accent and name', (t) async {
    var app = await launch(t);
    // Signed out: a deep link lands on sign-in.
    await deepLink(t, '/insights');
    await waitFor(t, find.text('Welcome back'));
    await signUp(t, 'Ed', newEmail('links'));
    await createTask(t, 'Linked task');
    final id = app.board.tasks.single.id;
    await deepLink(t, '/board/tasks/$id');
    await waitFor(t, k('title-field'));
    await deepLink(t, '/board/tasks/$id/delete');
    await waitFor(t, k('confirm-delete'));
    await systemBack(t);
    await waitGone(t, k('confirm-delete'));
    await systemBack(t);
    await waitFor(t, k('new-task'));
    await deepLink(t, '/insights');
    await waitFor(t, k('split-doing'));
    await deepLink(t, '/profile');
    await waitFor(t, k('rename-field'));
    // Rename and pick the violet accent.
    await t.enterText(k('rename-field'), 'Ed Stone');
    await tap(t, k('rename'), then: find.text('Name saved'));
    await tap(t, k('accent-violet'));
    await until(t, () => app.settings.state.accent.name == 'violet', 'violet accent');
    await step(t, const Duration(milliseconds: 300)); // the theme rebuilds
    final violet = Theme.of(t.element(k('rename-field'))).colorScheme.primary;
    await close(t, app);

    // Restart: still signed in, same accent and name, task there.
    app = await launch(t, signedOut: false);
    await waitFor(t, k('new-task'));
    expect(find.text('Linked task'), findsOneWidget);
    expect(app.session.user?.name, 'Ed Stone');
    await tap(t, k('tab-profile'), then: k('rename-field'));
    expect(Theme.of(t.element(k('rename-field'))).colorScheme.primary, violet);
    await tap(t, k('accent-teal'));
    // Signing out from anywhere shows sign-in (guard follows the session).
    await deepLink(t, '/board/tasks/$id');
    await waitFor(t, k('title-field'));
    unawaited(app.session.signOut());
    await waitFor(t, find.text('Welcome back'));
    await close(t, app);
  });

  testWidgets('offline: banner and retry when the server cannot be reached, back online', (t) async {
    var app = await launch(t);
    await signUp(t, 'Fe', newEmail('offline'));
    await createTask(t, 'Cached task');
    final token = app.session.token;
    await close(t, app);
    // Same saved session, a server that is not there.
    app = App(base: 'http://127.0.0.1:9');
    expect(app.session.token, token);
    await t.pumpWidget(app.widget());
    await waitFor(t, k('offline-banner'), limit: const Duration(seconds: 25));
    expect(find.text("Can't reach the server. Check your connection."), findsWidgets);
    await tap(t, find.text('Retry'));
    await step(t, const Duration(seconds: 2));
    expect(k('offline-banner'), findsOneWidget);
    await close(t, app);
    // Back online.
    app = await launch(t, signedOut: false);
    await waitFor(t, find.text('Cached task'));
    expect(k('offline-banner'), findsNothing);
    await close(t, app);
  });

  testWidgets('large board: 60 tasks, the column scrolls to the last one', (t) async {
    final app = await launch(t);
    await signUp(t, 'Gi', newEmail('large'));
    await t.runAsync(() async {
      for (var i = 1; i <= 60; i++) {
        await app.api.createTask('Bulk ${i.toString().padLeft(2, '0')}', '');
      }
    });
    await app.board.refresh();
    await waitFor(t, find.text('Bulk 01'));
    final list = find.descendant(of: k('column-todo'), matching: find.byType(Scrollable));
    await t.scrollUntilVisible(find.text('Bulk 60'), 400, scrollable: list.first);
    await step(t, const Duration(milliseconds: 300));
    expect(find.text('Bulk 60'), findsOneWidget);
    expect(app.board.columns.state[Status.todo]!.length, 60);
    // Pull to refresh at the top.
    await t.scrollUntilVisible(find.text('Bulk 01'), -800, scrollable: list.first);
    await t.fling(find.text('Bulk 01'), const Offset(0, 400), 1500);
    await step(t, const Duration(seconds: 2));
    expect(find.text('Bulk 01'), findsOneWidget);
    await close(t, app);
  });

  testWidgets('size and rotation: three columns side by side when wide, state kept', (t) async {
    final app = await launch(t);
    await signUp(t, 'Hu', newEmail('size'));
    await createTask(t, 'Stays put');
    final dpr = t.view.devicePixelRatio;
    t.view.physicalSize = const Size(1300, 900) * dpr;
    await step(t, const Duration(milliseconds: 600));
    final screen = Offset.zero & const Size(1300, 900);
    for (final c in ['todo', 'doing', 'done']) {
      final r = t.getRect(k('column-$c'));
      expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight - const Offset(1, 1)), isTrue, reason: '$c $r');
    }
    t.view.resetPhysicalSize();
    await step(t, const Duration(milliseconds: 600));
    // iPadOS ignores setPreferredOrientations for apps that support
    // multitasking (no UIRequiresFullScreen), so a real rotation can only be
    // forced on phones; the wide layout on iPad is covered by the size change
    // above (same guard as the kitchen sink's orientation scenario).
    final iPad = defaultTargetPlatform == TargetPlatform.iOS &&
        MediaQuery.sizeOf(t.element(k('new-task'))).shortestSide >= 600;
    if (mobile && !iPad) {
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft]);
      await until(t, () => MediaQuery.orientationOf(t.element(k('new-task'))) == Orientation.landscape, 'rotated', limit: const Duration(seconds: 12));
      await step(t, const Duration(milliseconds: 600));
      expect(find.text('Stays put'), findsOneWidget);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      await until(t, () => MediaQuery.orientationOf(t.element(k('new-task'))) == Orientation.portrait, 'rotated back', limit: const Duration(seconds: 12));
      await SystemChrome.setPreferredOrientations([]);
      await step(t, const Duration(milliseconds: 600));
    }
    expect(find.text('Stays put'), findsOneWidget);
    await close(t, app);
  });

  testWidgets('predictive back (Android): cancel keeps the task screen, commit closes it', (t) async {
    final app = await launch(t);
    await signUp(t, 'Iv', newEmail('back'));
    await createTask(t, 'Gesture task');
    await tap(t, find.text('Gesture task'), then: k('title-field'));
    await gesture(t, 'startBackGesture');
    await gesture(t, 'updateBackGestureProgress', 0.4);
    await gesture(t, 'cancelBackGesture');
    await step(t, const Duration(milliseconds: 600));
    expect(k('title-field'), findsOneWidget);
    await gesture(t, 'startBackGesture');
    await gesture(t, 'updateBackGestureProgress', 0.8);
    await gesture(t, 'commitBackGesture');
    await waitGone(t, k('title-field'));
    expect(k('new-task'), findsOneWidget);
    await close(t, app);
  }, skip: !android);
}
