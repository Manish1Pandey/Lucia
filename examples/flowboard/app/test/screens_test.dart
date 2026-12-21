import 'dart:io';

import 'package:flowboard/app.dart';
import 'package:flowboard/data/models.dart';
import 'package:flowboard/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  // Real time: the screens talk to a real server over real sockets.
  LiveTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  setUpAll(() => HttpOverrides.global = null);

  late TestServer server;
  late App app;
  late RecordedCrashes crashes;

  setUp(() async {
    server = await TestServer.start();
    final f = freshApp(server);
    app = f.app;
    crashes = f.crashes;
  });

  tearDown(() async {
    app.dispose();
    await server.stop();
  });

  /// Lets real I/O run, then draws frames, until [finder] shows.
  Future<void> waitFor(
    WidgetTester tester,
    Finder finder, {
    Duration limit = const Duration(seconds: 8),
  }) async {
    final end = DateTime.now().add(limit);
    while (finder.evaluate().isEmpty) {
      if (DateTime.now().isAfter(end)) {
        fail('not shown in $limit: $finder');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> io(WidgetTester tester, Future<void> Function() action) async {
    await tester.runAsync(action);
    await tester.pump();
  }

  Future<void> start(WidgetTester tester, {bool signedIn = true}) async {
    // The live binding's own 800 x 600 surface: a bigger view would be
    // scaled to fit, and pointer positions would no longer match.
    if (signedIn) {
      await io(
        tester,
        () => app.session.signUp('Ana', 'ana@example.com', 'password1'),
      );
    }
    await tester.pumpWidget(app.widget());
    await tester.pump();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  testWidgets(
    'signed out: sign-in shows; creating an account opens the board',
    (tester) async {
      await start(tester, signedIn: false);
      await waitFor(tester, find.text('Welcome back'));
      expect(app.nav.current.state.path, '/sign-in');
      await tester.tap(find.byKey(const Key('switch-mode')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Create your account'), findsOneWidget);

      await tester.tap(find.byKey(const Key('submit')));
      await tester.pump();
      expect(find.text('Enter your name'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('name')), 'Ana');
      await tester.enterText(find.byKey(const Key('email')), 'ana@example.com');
      await tester.enterText(find.byKey(const Key('password')), 'password1');
      await tester.tap(find.byKey(const Key('submit')));
      await waitFor(tester, find.text('Nothing planned. Add a task.'));
      expect(app.nav.current.state.path, '/board');
    },
  );

  testWidgets('a wrong password shows the server message', (tester) async {
    await start(tester);
    await io(tester, app.session.signOut);
    await waitFor(tester, find.text('Welcome back'));
    await tester.enterText(find.byKey(const Key('email')), 'ana@example.com');
    await tester.enterText(
      find.byKey(const Key('password')),
      'not-the-password',
    );
    await tester.tap(find.byKey(const Key('submit')));
    await waitFor(tester, find.byKey(const Key('auth-error')));
    expect(find.text('Wrong email or password.'), findsOneWidget);
    expect(crashes.errors, isEmpty);
  });

  testWidgets(
    'new task from the sheet; open it, add and tick a step; card shows 1/1',
    (tester) async {
      await start(tester);
      await waitFor(tester, find.text('Nothing planned. Add a task.'));
      await tester.tap(find.byKey(const Key('new-task')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(
        find.byKey(const Key('new-title')),
        'Write release notes',
      );
      await tester.tap(find.byKey(const Key('create')));
      await waitFor(tester, find.text('Write release notes'));
      expect(find.byKey(const Key('new-title')), findsNothing);

      await tester.tap(find.text('Write release notes'));
      await waitFor(tester, find.byKey(const Key('title-field')));
      final id = app.board.tasks.single.id;
      expect(app.nav.current.state.path, '/board/tasks/$id');

      await tester.enterText(find.byKey(const Key('item-field')), 'Draft');
      await tester.tap(find.byKey(const Key('add-item')));
      await waitFor(tester, find.byKey(const Key('item-Draft')));
      await tester.tap(find.byKey(const Key('item-Draft')));
      await waitFor(tester, find.text('1/1'));

      await tester.tap(find.byKey(const Key('back')));
      await waitFor(tester, find.byKey(const Key('new-task')));
      expect(app.nav.current.state.path, '/board');
      expect(find.text('1/1'), findsOneWidget);
    },
  );

  testWidgets('drag a card to Doing, then undo', (tester) async {
    await start(tester);
    await io(tester, () => app.board.create('Fix login bug', '').then((_) {}));
    await waitFor(tester, find.text('Fix login bug'));

    final card = tester.getCenter(find.text('Fix login bug'));
    final doing = tester.getCenter(find.byKey(const Key('column-doing')));
    final gesture = await tester.startGesture(card);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    for (var i = 1; i <= 10; i++) {
      await gesture.moveTo(Offset.lerp(card, doing, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    await waitFor(tester, find.text('Moved to Doing'));
    expect(
      [for (final t in app.board.columns.state[Status.doing]!) t.title],
      ['Fix login bug'],
    );

    await tester.tap(find.text('Undo'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(
      [for (final t in app.board.columns.state[Status.todo]!) t.title],
      ['Fix login bug'],
    );
    final (_, json) =
        await tester.runAsync(
          () => server.call('GET', '/tasks', token: app.session.token),
        ) ??
        (0, null);
    expect(((json! as List).single as Map)['status'], 'todo');

    // The undo snack bar times out, so a later message is not stuck behind it.
    await waitFor(tester, find.text('Fix login bug'));
    final from = tester.getCenter(find.text('Fix login bug'));
    final again = await tester.startGesture(from);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    for (var i = 1; i <= 10; i++) {
      await again.moveTo(Offset.lerp(from, doing, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await again.up();
    await waitFor(tester, find.text('Moved to Doing'));
    app.nav.snack('Later message');
    await waitFor(
      tester,
      find.text('Later message'),
      limit: const Duration(seconds: 9),
    );
  });

  testWidgets('delete through the dialog URL', (tester) async {
    await start(tester);
    late Task task;
    await io(tester, () async => task = await app.board.create('Old idea', ''));
    await waitFor(tester, find.text('Old idea'));
    app.nav.goUrl('/board/tasks/${task.id}');
    await waitFor(tester, find.byKey(const Key('delete-task')));
    await tester.tap(find.byKey(const Key('delete-task')));
    await waitFor(tester, find.text('Delete task?'));
    expect(app.nav.current.state.path, '/board/tasks/${task.id}/delete');
    await tester.tap(find.byKey(const Key('confirm-delete')));
    await waitFor(tester, find.text('Task deleted'));
    expect(app.nav.current.state.path, '/board');
    expect(find.text('Old idea'), findsNothing);
  });

  testWidgets('search finds a task and opens it', (tester) async {
    await start(tester);
    await io(tester, () async {
      await app.board.create('Quarterly report', '');
      await app.board.create('Groceries', 'milk, report card');
      await app.board.create('Gym', '');
    });
    await waitFor(tester, find.text('Gym'));
    await tester.tap(find.byKey(const Key('open-search')));
    await waitFor(tester, find.byKey(const Key('search-field')));
    expect(app.nav.current.state.path, '/search');
    await tester.enterText(find.byKey(const Key('search-field')), 'report');
    await tester.pump(const Duration(milliseconds: 350));
    await waitFor(tester, find.text('Groceries'));
    expect(find.text('Gym'), findsNothing);
    await tester.tap(find.text('Groceries'));
    await waitFor(tester, find.byKey(const Key('title-field')));
    expect(app.nav.current.state.path, startsWith('/board/tasks/'));
  });

  testWidgets(
    'tabs: quick focus changes the timer; accent changes the theme; sign out',
    (tester) async {
      await start(tester);
      await waitFor(tester, find.byKey(const Key('tab-focus')));
      await tester.tap(find.byKey(const Key('tab-focus')));
      await waitFor(tester, find.text('25:00'));
      expect(app.nav.current.state.path, '/focus');

      await tester.tap(find.byKey(const Key('tab-profile')));
      await waitFor(tester, find.byKey(const Key('quick-focus')));
      expect(find.byKey(const Key('profile-name')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('rename-field')),
        'Ana Maria',
      );
      await tester.tap(find.byKey(const Key('rename')));
      await waitFor(tester, find.text('Name saved'));
      expect(find.text('Ana Maria'), findsWidgets);
      app.nav.hideSnack();
      await tester.pump(const Duration(milliseconds: 400)); // slides away
      await tester.tap(find.byKey(const Key('quick-focus')));
      await tester.tap(find.byKey(const Key('accent-violet')));
      await tester.pump(const Duration(milliseconds: 400));
      final theme = Theme.of(
        tester.element(find.byKey(const Key('quick-focus'))),
      );
      expect(theme.colorScheme.primary, Palette.violet);

      await tester.tap(find.byKey(const Key('tab-focus')));
      await waitFor(tester, find.text('05:00'));

      await tester.tap(find.byKey(const Key('tab-profile')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.dragUntilVisible(
        find.byKey(const Key('sign-out')),
        find.byKey(const Key('profile-list')),
        const Offset(0, -200),
      );
      await tester.ensureVisible(find.byKey(const Key('sign-out')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const Key('sign-out')));
      await waitFor(tester, find.text('Welcome back'));
      expect(app.nav.current.state.path, '/sign-in');
    },
  );

  testWidgets('insights count a finished task', (tester) async {
    await start(tester);
    await io(tester, () async {
      final t = await app.board.create('Done thing', '');
      await app.board.move(t, Status.done, 0);
      await app.board.create('Open thing', '');
      await app.insights.refresh();
    });
    await tester.tap(find.byKey(const Key('tab-insights')));
    await waitFor(tester, find.byKey(const Key('stat-done')));
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.descendant(
        of: find.byKey(const Key('stat-done')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('split-todo')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('offline banner shows when the server is gone', (tester) async {
    await start(tester);
    await waitFor(tester, find.text('Nothing planned. Add a task.'));
    expect(find.byKey(const Key('offline-banner')), findsNothing);
    await io(tester, server.stop);
    await io(tester, app.board.refresh);
    await waitFor(tester, find.byKey(const Key('offline-banner')));
    expect(crashes.errors, isEmpty);
  });
}
