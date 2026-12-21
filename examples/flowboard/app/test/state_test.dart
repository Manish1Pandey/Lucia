import 'dart:io';

import 'package:flowboard/app.dart';
import 'package:flowboard/data/api.dart';
import 'package:flowboard/data/models.dart';
import 'package:flowboard/state/settings.dart';
import 'package:flowboard/state/task_detail.dart';
import 'package:flowboard/ui/theme.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_net/lucia_net.dart';

import 'support.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  late TestServer server;
  late App app;
  late RecordedCrashes crashes;
  late RecordedAnalytics analytics;

  setUp(() async {
    server = await TestServer.start();
    final f = freshApp(server);
    app = f.app;
    crashes = f.crashes;
    analytics = f.analytics;
  });

  tearDown(() async {
    app.dispose();
    await server.stop();
  });

  Future<void> signUp([String email = 'ana@example.com']) async {
    await app.session.signUp('Ana', email, 'password1');
    expect(app.session.signingUp.state, isA<AsyncData<void>>(), reason: '${app.session.signingUp.state}');
    await until(() => app.board.state is AsyncData);
  }

  List<String> titles(Status s) => [for (final t in app.board.columns.state[s]!) t.title];

  group('session', () {
    test('sign-up signs in, loads the board and the insights', () async {
      await signUp();
      expect(app.session.user?.name, 'Ana');
      expect(app.session.token, isNotEmpty);
      expect(app.board.tasks, isEmpty);
      await until(() => app.insights.state is AsyncData);
      expect(app.insights.state.data!.total, 0);
      expect(analytics.events, containsAll(['sign_up_started', 'sign_up_done']));
    });

    test('a wrong password shows the server message and files no crash report', () async {
      await signUp();
      await app.session.signOut();
      expect(app.session.state, isNull);
      await app.session.signIn('ana@example.com', 'wrong-password');
      final state = app.session.signingIn.state;
      expect(state, isA<AsyncError<void>>());
      final error = (state! as AsyncError<void>).error;
      expect(error, isA<NetHttpError>().having((e) => e.status, 'status', 401));
      expect(describe(error), 'Wrong email or password.');
      expect(crashes.errors, isEmpty);
      expect(analytics.events, contains('sign_in_failed'));
    });

    test('a taken email is refused with the server message', () async {
      await signUp();
      await app.session.signOut();
      await app.session.signUp('Bo', 'ana@example.com', 'password1');
      final error = (app.session.signingUp.state! as AsyncError<void>).error;
      expect(describe(error), 'That email already has an account.');
    });

    test('the server ending the session signs the app out', () async {
      await signUp();
      final (status, _) = await server.call('POST', '/auth/signout', token: app.session.token);
      expect(status, 204);
      await expectLater(app.board.refresh(), completes);
      expect(app.session.state, isNull);
      expect(app.board.tasks, isEmpty);
    });

    test('the session survives a restart (persisted)', () async {
      await signUp();
      await Future<void>.delayed(Duration.zero);
      final storage = Lucia.storage!;
      final again = App(base: server.base);
      addTearDown(again.dispose);
      expect(Lucia.storage, same(storage));
      expect(again.session.user?.email, 'ana@example.com');
      await until(() => again.board.state is AsyncData);
    });

    test('rename updates the user', () async {
      await signUp();
      await app.session.rename('Ana Maria');
      expect(app.session.user?.name, 'Ana Maria');
      final (_, me) = await server.call('GET', '/me', token: app.session.token);
      expect((me! as Map)['name'], 'Ana Maria');
    });
  });

  group('board', () {
    test('create, reorder in a column, move across, undo; order survives a reload', () async {
      await signUp();
      final a = await app.board.create('Alpha', '');
      await app.board.create('Beta', 'second');
      final c = await app.board.create('Gamma', '');
      expect(titles(Status.todo), ['Alpha', 'Beta', 'Gamma']);

      await app.board.move(c, Status.todo, 0);
      expect(titles(Status.todo), ['Gamma', 'Alpha', 'Beta']);

      await app.board.move(app.board.tasks.firstWhere((t) => t.id == a.id), Status.doing, 0);
      expect(titles(Status.todo), ['Gamma', 'Beta']);
      expect(titles(Status.doing), ['Alpha']);

      await app.board.refresh();
      expect(titles(Status.todo), ['Gamma', 'Beta']);
      expect(titles(Status.doing), ['Alpha']);

      await app.board.undoMove();
      expect(titles(Status.todo), ['Gamma', 'Alpha', 'Beta']);
      expect(titles(Status.doing), isEmpty);
      expect(app.board.lastMove, isNull);
      await app.board.refresh();
      expect(titles(Status.todo), ['Gamma', 'Alpha', 'Beta']);
    });

    test('dropping between two cards lands between them', () async {
      await signUp();
      final a = await app.board.create('A', '');
      final b = await app.board.create('B', '');
      final c = await app.board.create('C', '');
      await app.board.move(c, Status.done, 0);
      await app.board.move(app.board.tasks.firstWhere((t) => t.id == a.id), Status.done, 1);
      await app.board.move(app.board.tasks.firstWhere((t) => t.id == b.id), Status.done, 1);
      expect(titles(Status.done), ['C', 'B', 'A']);
      await app.board.refresh();
      expect(titles(Status.done), ['C', 'B', 'A']);
    });

    test('a failed move is taken back', () async {
      await signUp();
      final a = await app.board.create('Doomed', '');
      final (status, _) = await server.call('DELETE', '/tasks/${a.id}', token: app.session.token);
      expect(status, 204);
      await expectLater(app.board.move(a, Status.done, 0), throwsA(isA<NetHttpError>()));
      expect(titles(Status.todo), ['Doomed']);
      expect(titles(Status.done), isEmpty);
      expect(app.board.lastMove, isNull);
      expect(crashes.errors, isEmpty);
    });

    test('offline: the banner flag drops, the last board stays', () async {
      await signUp();
      await app.board.create('Kept', '');
      await server.stop();
      await app.board.refresh();
      expect(app.connection.online.value, isFalse);
      expect(app.board.state, isA<AsyncError<List<Task>>>());
      expect(titles(Status.todo), ['Kept']);
      expect(crashes.errors, isEmpty);
    });
  });

  group('task detail', () {
    test('checklist add/toggle/remove keeps the board card in step', () async {
      await signUp();
      final task = await app.board.create('Ship', '');
      final detail = TaskDetail(task.id, app.api, app.board);
      addTearDown(detail.dispose);
      await until(() => detail.state is AsyncData);
      await detail.addItem('write');
      await detail.addItem('test');
      expect(detail.task!.itemCount, 2);
      await detail.toggle(detail.task!.items!.first);
      expect(detail.task!.doneCount, 1);
      final card = app.board.tasks.single;
      expect((card.doneCount, card.itemCount), (1, 2));
      await detail.removeItem(detail.task!.items!.last);
      expect((app.board.tasks.single.doneCount, app.board.tasks.single.itemCount), (1, 1));
      final (_, json) = await server.call('GET', '/tasks/${task.id}', token: app.session.token);
      expect(((json! as Map)['items'] as List).length, 1);
    });

    test('title and notes save after a pause, once', () async {
      await signUp();
      final task = await app.board.create('Draft', '');
      final detail = TaskDetail(task.id, app.api, app.board);
      addTearDown(detail.dispose);
      await until(() => detail.state is AsyncData);
      for (final t in ['F', 'Fi', 'Fin', 'Final']) {
        detail.editTitle(t);
      }
      detail.editNotes('notes here');
      expect(app.board.tasks.single.title, 'Draft');
      await until(() => detail.saving.value == 'Saved' && app.board.tasks.single.notes == 'notes here');
      expect(app.board.tasks.single.title, 'Final');
      final (_, json) = await server.call('GET', '/tasks/${task.id}', token: app.session.token);
      expect((json! as Map)['title'], 'Final');
      expect((json as Map)['notes'], 'notes here');
    });

    test('status change moves the card to the end of the new column', () async {
      await signUp();
      final first = await app.board.create('First', '');
      await app.board.move(first, Status.doing, 0);
      final task = await app.board.create('Second', '');
      final detail = TaskDetail(task.id, app.api, app.board);
      addTearDown(detail.dispose);
      await until(() => detail.state is AsyncData);
      await detail.setStatus(Status.doing);
      expect(detail.task!.status, Status.doing);
      expect(titles(Status.doing), ['First', 'Second']);
    });

    test('delete removes it from the board and the server', () async {
      await signUp();
      final task = await app.board.create('Gone', '');
      final detail = TaskDetail(task.id, app.api, app.board);
      addTearDown(detail.dispose);
      await until(() => detail.state is AsyncData);
      await detail.delete();
      expect(app.board.tasks, isEmpty);
      final (status, _) = await server.call('GET', '/tasks/${task.id}', token: app.session.token);
      expect(status, 404);
    });

    test('a missing task shows the error, not a crash', () async {
      await signUp();
      final detail = TaskDetail(9999, app.api, app.board);
      addTearDown(detail.dispose);
      await until(() => detail.state is AsyncError);
      expect(describe((detail.state as AsyncError).error), 'No such task.');
      expect(crashes.errors, isEmpty);
    });
  });

  test('search waits for a pause and shows the latest answer', () async {
    await signUp();
    await app.board.create('Alpha launch', '');
    await app.board.create('Beta', 'alpine notes');
    await app.board.create('Gamma', '');
    for (final q in ['a', 'al', 'alp']) {
      app.search.type(q);
    }
    expect(app.search.state.data, isEmpty);
    await until(() => app.search.state is AsyncData && app.search.state.data!.isNotEmpty);
    expect([for (final t in app.search.state.data!) t.title]..sort(), ['Alpha launch', 'Beta']);
    expect(analytics.events.where((e) => e == 'search').length, 1);
    app.search.type('');
    await until(() => app.search.state.data!.isEmpty);
  });

  test('focus: a finished session is saved and shows in insights', () async {
    app.dispose();
    final f = freshApp(server, focusSecond: const Duration(milliseconds: 1));
    app = f.app;
    await signUp();
    final task = await app.board.create('Deep work', '');
    app.settings.setQuickFocus(true);
    expect(app.focus.state.total, const Duration(minutes: 5));
    app.focus.choose(task.id);
    app.focus.start();
    expect(app.focus.state.running, isTrue);
    await until(() => app.focus.finished.value == 1, limit: const Duration(seconds: 10));
    expect(app.focus.state.left, Duration.zero);
    await until(() => app.insights.state.data?.focusToday == 5);
    expect(app.insights.state.data!.focusWeek, 5);
  });

  test('focus: pause keeps the time, reset goes back', () async {
    app.dispose();
    final f = freshApp(server, focusSecond: const Duration(milliseconds: 5));
    app = f.app;
    await signUp();
    app.focus.start();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    app.focus.pause();
    final left = app.focus.state.left;
    expect(left, lessThan(const Duration(minutes: 25)));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(app.focus.state.left, left);
    app.focus.reset();
    expect(app.focus.state.left, const Duration(minutes: 25));
  });

  test('settings persist', () async {
    app.settings.setAccent(Accent.violet);
    app.settings.setQuickFocus(true);
    await Future<void>.delayed(Duration.zero);
    final again = Settings();
    expect(again.state, (accent: Accent.violet, quickFocus: true));
  });
}
