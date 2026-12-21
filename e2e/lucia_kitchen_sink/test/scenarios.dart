// Every Lucia package feature, driven through the real kitchen sink app.
//
// (In test/ so the web test compiler can reach it.) Run on a device by integration_test/ks_test.dart (real time, real
// storage, real network to tool/server.dart) and in Chrome by
// test/web_e2e_test.dart (`flutter test --platform chrome`). The helpers
// work with both bindings: each step waits in real time (network, files)
// and advances the test clock by the same amount.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_kitchen_sink/src/app.dart';
import 'package:lucia_kitchen_sink/src/cipher.dart';
import 'package:lucia_kitchen_sink/src/platform.dart';

Finder k(String key) => find.byKey(ValueKey(key));

String textOf(String key) {
  final w = k(key).evaluate().single.widget;
  return (w as Text).data!;
}

bool get _live => TestWidgetsFlutterBinding.instance is LiveTestWidgetsFlutterBinding;

/// Waits [d] in real time and on the test clock, then draws a frame.
Future<void> step(WidgetTester t, [Duration d = const Duration(milliseconds: 50)]) async {
  await t.runAsync(() => Future<void>.delayed(d));
  await t.pump(_live ? null : d);
}

Future<void> waitFor(
  WidgetTester t,
  Finder f, {
  Duration limit = const Duration(seconds: 15),
  Duration settle = const Duration(milliseconds: 450),
}) async {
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

Future<void> waitText(WidgetTester t, String key, String text, {Duration limit = const Duration(seconds: 15)}) async {
  final end = DateTime.now().add(limit);
  while (k(key).evaluate().isEmpty || textOf(key) != text) {
    if (DateTime.now().isAfter(end)) {
      fail('$key: expected "$text", found "${k(key).evaluate().isEmpty ? '<none>' : textOf(key)}"');
    }
    await step(t);
  }
}

Future<void> tap(WidgetTester t, String key, {Finder? then}) async {
  await t.ensureVisible(k(key));
  await t.pump();
  await t.tap(k(key));
  await step(t, const Duration(milliseconds: 100));
  if (then != null) await waitFor(t, then);
}

Future<void> type(WidgetTester t, String key, String text) async {
  final field = find.descendant(
    of: k(key),
    matching: find.byType(EditableText),
    matchRoot: true,
  );
  await t.ensureVisible(field);
  await t.tap(field);
  await t.enterText(field, text);
  await step(t, const Duration(milliseconds: 100));
}

/// The system back button (Android back, browser back, Escape).
Future<void> systemBack(WidgetTester t) async {
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    SystemChannels.navigation.codec.encodeMethodCall(const MethodCall('popRoute')),
    (_) {},
  );
  await step(t, const Duration(milliseconds: 100));
}

/// A deep link from the platform (an app link, a URL typed in the browser).
Future<void> deepLink(WidgetTester t, String location) async {
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    SystemChannels.navigation.codec.encodeMethodCall(
      MethodCall('pushRouteInformation', {'location': location, 'state': null}),
    ),
    (_) {},
  );
  await step(t, const Duration(milliseconds: 100));
}

Future<void> backGesture(WidgetTester t, String method, [double progress = 0]) async {
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.backGesture.name,
    SystemChannels.backGesture.codec.encodeMethodCall(
      MethodCall(method, {
        'touchOffset': [10.0, 300.0],
        'progress': progress,
        'swipeEdge': 0,
      }),
    ),
    (_) {},
  );
  await step(t);
}

/// Starts the app the way main() does, on the real storage.
Future<KitchenApp> launch(WidgetTester t, {bool fromDisk = false}) async {
  await t.runAsync(() => KitchenApp.setUpStorage(fromDisk: fromDisk));
  final app = KitchenApp();
  await t.pumpWidget(app.widget());
  await waitFor(t, k('count'));
  return app;
}

/// Closes the app, letting pending saves reach the disk.
Future<void> close(WidgetTester t, KitchenApp app) async {
  await t.pumpWidget(const SizedBox());
  app.dispose();
  await step(t, const Duration(milliseconds: 900));
}

bool get android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
bool get mobile => !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// All scenarios.
void scenarios() {
  setUpAll(() async {
    await KitchenApp.setUpStorage();
    await Lucia.clearPersisted();
  });

  tearDown(() {
    Lucia.locale.value = 'en';
  });

  testWidgets('tabs, counter with undo/redo, persisted list with undo/redo', (t) async {
    final app = await launch(t);
    expect(textOf('count'), 'Count 0');
    await tap(t, 'inc');
    await tap(t, 'inc');
    await tap(t, 'inc');
    await tap(t, 'dec');
    await waitText(t, 'count', 'Count 2');
    await tap(t, 'undo');
    await waitText(t, 'count', 'Count 3');
    await tap(t, 'undo');
    await tap(t, 'undo');
    await waitText(t, 'count', 'Count 1');
    await tap(t, 'redo');
    await waitText(t, 'count', 'Count 2');

    await type(t, 'note-field-0', 'buy milk');
    await tap(t, 'add-note');
    await type(t, 'note-field-1', 'call Asha');
    await tap(t, 'add-note');
    await waitText(t, 'note-count', '2 notes');
    expect(textOf('note-1'), 'call Asha');
    await tap(t, 'notes-undo');
    await waitText(t, 'note-count', '1 notes');
    await tap(t, 'notes-redo');
    await waitText(t, 'note-count', '2 notes');

    // Every tab, and back to the first keeps its state.
    for (final tab in ['forms', 'data', 'live', 'settings', 'home']) {
      await tap(t, 'tab-$tab');
      await step(t, const Duration(milliseconds: 400));
    }
    expect(textOf('count'), 'Count 2');
    expect(textOf('note-count'), '2 notes');
    await close(t, app);
  });

  testWidgets('push and pop with results, screen stores, dialog screens, back with dialogs and sheets open', (t) async {
    final app = await launch(t);
    // Push, then close with a result.
    await tap(t, 'open-detail', then: k('detail-title'));
    expect(textOf('detail-title'), 'Item 7');
    await tap(t, 'detail-inc');
    await tap(t, 'detail-inc');
    await waitText(t, 'detail-count', 'Taps 2');
    // A second detail has its own screen store.
    await tap(t, 'detail-next', then: find.text('Item 8'));
    await waitText(t, 'detail-count', 'Taps 0');
    await systemBack(t);
    await waitGone(t, find.text('Item 8'));
    await waitFor(t, find.text('Taps 2'));
    await tap(t, 'detail-done');
    await waitText(t, 'last-result', 'Result done-7');
    await waitGone(t, k('detail-title'));

    // The screen store is gone with its screen: a new one starts at 0.
    await tap(t, 'open-detail', then: k('detail-title'));
    await waitText(t, 'detail-count', 'Taps 0');
    // A dialog screen (ScreenKind.dialog) with a result: keep, then delete.
    await tap(t, 'detail-delete', then: k('confirm-text'));
    await tap(t, 'confirm-no');
    await waitGone(t, k('confirm-text'));
    expect(k('detail-title'), findsOneWidget);
    // System back with the dialog screen open closes only the dialog.
    await tap(t, 'detail-delete', then: k('confirm-text'));
    await systemBack(t);
    await waitGone(t, k('confirm-text'));
    expect(k('detail-title'), findsOneWidget);
    await tap(t, 'detail-delete', then: k('confirm-text'));
    await tap(t, 'confirm-yes');
    await waitText(t, 'last-result', 'Result deleted-7');
    await waitGone(t, k('detail-title'));

    // nav.dialog: barrier result, system back closes it with null.
    await tap(t, 'show-dialog', then: k('dialog-text'));
    await tap(t, 'dialog-yes');
    await waitText(t, 'last-result', 'Result dialog true');
    await tap(t, 'show-dialog', then: k('dialog-text'));
    await systemBack(t);
    await waitText(t, 'last-result', 'Result dialog null');
    await waitGone(t, k('dialog-text'));

    // nav.sheet: a result, and system back closes it.
    await tap(t, 'show-sheet', then: k('sheet-text'));
    await tap(t, 'sheet-ok');
    await waitText(t, 'last-result', 'Result sheet ok');
    await tap(t, 'show-sheet', then: k('sheet-text'));
    await systemBack(t);
    await waitText(t, 'last-result', 'Result sheet null');

    // A pushed screen with a dialog over it: back closes the dialog, then the screen.
    await tap(t, 'open-detail', then: k('detail-title'));
    await t.runAsync(() async {
      unawaited(app.nav.dialog<void>(const Text('over detail', key: ValueKey('over'))));
    });
    await waitFor(t, k('over'));
    await systemBack(t);
    await waitGone(t, k('over'));
    expect(k('detail-title'), findsOneWidget);
    await systemBack(t);
    await waitText(t, 'last-result', 'Result null');
    expect(app.nav.canBack, isFalse);
    await close(t, app);
  });

  testWidgets('deep links from the platform, guards that follow a store', (t) async {
    final app = await launch(t);
    await deepLink(t, '/home/items/42');
    await waitFor(t, find.text('Item 42'));
    // The parent screen is under it: back goes home.
    await systemBack(t);
    await waitFor(t, k('count'));
    await deepLink(t, '/data');
    await waitFor(t, k('items-load'));
    await deepLink(t, '/settings');
    await waitFor(t, k('greeting'));
    // A path parameter that does not parse: not found, app still works.
    await deepLink(t, '/home/items/abc');
    await step(t, const Duration(milliseconds: 500));
    expect(find.text('Item abc'), findsNothing);
    await deepLink(t, '/home');
    await waitFor(t, k('count'));
    // Guard: locked secret goes home; after unlocking it opens.
    await deepLink(t, '/secret');
    await step(t, const Duration(milliseconds: 500));
    expect(k('secret-page'), findsNothing);
    await tap(t, 'unlock');
    await tap(t, 'open-secret', then: k('secret-page'));
    await tap(t, 'simple-back');
    await waitGone(t, k('secret-page'));
    // Tabs by deep link keep each tab's stack.
    await deepLink(t, '/home/items/5');
    await waitFor(t, find.text('Item 5'));
    await tap(t, 'tab-forms', then: k('draft-field'));
    await tap(t, 'tab-home', then: find.text('Item 5'));
    // Selecting the selected tab goes back to its first screen.
    await tap(t, 'tab-home');
    await waitFor(t, k('count'));
    expect(app.nav.current.state.path, '/home');
    await close(t, app);
  });

  testWidgets('every screen transition pushes and pops', (t) async {
    final app = await launch(t);
    for (final name in app.fx.keys) {
      await tap(t, 'fx-$name', then: k('fx-$name-page'));
      await systemBack(t);
      await waitGone(t, k('fx-$name-page'));
      expect(k('count'), findsOneWidget, reason: name);
    }
    await tap(t, 'open-about', then: k('about-page'));
    await tap(t, 'simple-back');
    await waitGone(t, k('about-page'));
    await close(t, app);
  });

  testWidgets('forms: validation, server error, success, leave guard with discard dialog', (t) async {
    final app = await launch(t);
    await tap(t, 'open-signup', then: k('su-submit'));
    // Submitting empty shows every error and sends nothing.
    await tap(t, 'su-submit');
    await waitFor(t, k('error-name'));
    expect(k('error-email'), findsOneWidget);
    expect(k('error-password'), findsOneWidget);
    expect(textOf('su-status'), 'Incomplete');
    await type(t, 'su-name', 'Asha');
    await type(t, 'su-email', 'not-an-email');
    await waitFor(t, find.text('Enter a valid email'));
    await type(t, 'su-email', 'taken@example.com');
    await type(t, 'su-password', 'short');
    await waitFor(t, find.text('At least 8 characters'));
    await type(t, 'su-password', 'long enough');
    await type(t, 'su-confirm', 'different!');
    await waitFor(t, find.text('Passwords differ'));
    await type(t, 'su-confirm', 'long enough');
    await waitText(t, 'su-status', 'Ready');
    // The server says the email is used: shown on the field.
    await tap(t, 'su-submit');
    await waitFor(t, find.text('This email is already used.'));
    // Editing clears the server error.
    await type(t, 'su-email', 'asha@example.com');
    await waitGone(t, find.text('This email is already used.'));
    // Leaving with changes asks; Stay keeps the screen.
    await tap(t, 'su-back', then: k('discard-text'));
    await tap(t, 'discard-no');
    await waitGone(t, k('discard-text'));
    expect(k('su-submit'), findsOneWidget);
    // System back asks too; back again closes the question (stays).
    await systemBack(t);
    await waitFor(t, k('discard-text'));
    await systemBack(t);
    await waitGone(t, k('discard-text'));
    expect(k('su-submit'), findsOneWidget);
    // Success: saved, so leaving does not ask.
    await tap(t, 'su-submit');
    await waitText(t, 'su-status', 'Welcome Asha');
    await tap(t, 'su-back');
    await waitGone(t, k('su-submit'));
    expect(k('discard-text'), findsNothing);
    // Dirty again, then discard.
    await tap(t, 'open-signup', then: k('su-submit'));
    await type(t, 'su-name', 'Ravi');
    await tap(t, 'su-back', then: k('discard-text'));
    await tap(t, 'discard-yes');
    await waitGone(t, k('su-submit'));
    expect(k('count'), findsOneWidget);
    await close(t, app);
  });

  testWidgets('async data over lucia_net: loading, error, retry, retried calls', (t) async {
    final app = await launch(t);
    await tap(t, 'tab-data', then: k('items-load'));
    await tap(t, 'items-load');
    await waitFor(t, k('items-loading'), settle: Duration.zero);
    await waitFor(t, k('items-count'));
    expect(textOf('items-count'), '30 items');
    expect(textOf('item-1'), 'Item 1');
    // The server fails (500 is not retried): error, then Retry works.
    await tap(t, 'items-fail-next');
    await tap(t, 'items-load');
    await waitFor(t, k('items-error'));
    expect(textOf('items-error-text'), 'Server error 500');
    await tap(t, 'items-retry');
    await waitFor(t, k('items-count'));
    // 503 twice, then 200: Net's retry policy hides the failures.
    await tap(t, 'flaky');
    await waitText(t, 'flaky-result', 'Flaky: ok after 3');
    await close(t, app);
  });

  testWidgets('large lists: 10,000 rows scroll and select with undo; paged list loads every page', (t) async {
    final app = await launch(t);
    await tap(t, 'tab-data', then: k('open-big'));
    await tap(t, 'open-big', then: k('big-list'));
    await tap(t, 'row-3');
    await waitText(t, 'sel-count', 'Selected 1');
    final big = find.descendant(of: k('big-list'), matching: find.byType(Scrollable));
    // Real drags first, then a jump: 10,000 rows are 440,000 px, more than
    // scrollUntilVisible's 50 drags cover.
    for (var i = 0; i < 5; i++) {
      await t.drag(big, const Offset(0, -2000));
      await step(t, const Duration(milliseconds: 50));
    }
    final position = t.state<ScrollableState>(big).position;
    position.jumpTo(position.maxScrollExtent - 2000);
    await step(t, const Duration(milliseconds: 100));
    await t.scrollUntilVisible(k('row-9999'), 400, scrollable: big);
    await step(t, const Duration(milliseconds: 300));
    await tap(t, 'row-9999');
    await waitText(t, 'sel-count', 'Selected 2');
    await t.fling(k('big-list'), const Offset(0, 3000), 8000);
    await step(t, const Duration(milliseconds: 1500));
    await tap(t, 'sel-undo');
    await waitText(t, 'sel-count', 'Selected 1');
    // Changing a row in the big ListCell redraws it.
    app.big[0] = 123456;
    t.state<ScrollableState>(big).position.jumpTo(0);
    await step(t, const Duration(milliseconds: 100));
    await waitFor(t, find.text('Row 123456'));
    await systemBack(t);
    await waitFor(t, k('open-paged'));
    await tap(t, 'open-paged', then: k('paged-list'));
    final scrollable = find.descendant(of: k('paged-list'), matching: find.byType(Scrollable));
    final end = DateTime.now().add(const Duration(seconds: 30));
    while (textOf('paged-count') != '100 loaded, more: false') {
      if (DateTime.now().isAfter(end)) fail('paged: ${textOf('paged-count')}');
      await t.drag(scrollable, const Offset(0, -600));
      await step(t, const Duration(milliseconds: 200));
    }
    await t.scrollUntilVisible(k('p-99'), 300, scrollable: scrollable);
    expect(find.text('N 99'), findsOneWidget);
    await close(t, app);
  });

  testWidgets('NetSocket: echo, server kick, reconnect, queued messages', (t) async {
    final app = await launch(t);
    await tap(t, 'tab-live', then: k('live-connect'));
    expect(textOf('socket-state'), 'Socket idle');
    await tap(t, 'live-connect');
    await waitText(t, 'socket-state', 'Socket open');
    await type(t, 'live-field', 'hello');
    await tap(t, 'live-send');
    await waitFor(t, find.text('echo:hello'));
    // The server drops every socket: the client reconnects by itself.
    final states = <String>[];
    final sub = app.live.socket.state.stream.listen((s) => states.add(s.name));
    await tap(t, 'live-kick');
    // Sent while the connection is down: queued, delivered after reconnect.
    app.live.send('while-down');
    await waitFor(t, find.text('echo:while-down'), limit: const Duration(seconds: 20));
    await waitText(t, 'socket-state', 'Socket open');
    // Through runAsync: cancel() returns an already-completed root-zone
    // future; awaiting it directly resumes the body outside fake async and
    // the next pump never completes (flutter test --platform chrome).
    await t.runAsync(sub.cancel);
    expect(states, contains('reconnecting'), reason: '$states');
    await type(t, 'live-field', 'after');
    await tap(t, 'live-send');
    await waitFor(t, find.text('echo:after'));
    await close(t, app);
  });

  testWidgets('translations: switch locale, fallback chain, plurals, tab labels', (t) async {
    final app = await launch(t);
    await tap(t, 'tab-settings', then: k('greeting'));
    expect(textOf('greeting'), 'Hello Asha');
    expect(textOf('plural-3'), '3 items');
    expect(textOf('plural-1'), '1 item');
    await tap(t, 'lang-hi');
    await waitText(t, 'greeting', 'नमस्ते Asha');
    expect(textOf('plural-3'), '3 चीज़ें');
    expect(find.text('होम'), findsOneWidget);
    expect(find.text('सेटिंग्स'), findsOneWidget);
    // Missing in hi: from the fallback (en).
    expect(find.text('Forms'), findsOneWidget);
    await tap(t, 'lang-pt_BR');
    // pt_BR: own text, then pt, then en.
    await waitText(t, 'greeting', 'Olá Asha');
    expect(find.text('Ajustes'), findsOneWidget);
    expect(find.text('Início'), findsOneWidget);
    expect(find.text('Live'), findsOneWidget);
    expect(textOf('plural-3'), '3 itens');
    expect(Localizations.localeOf(t.element(k('greeting'))), const Locale('pt', 'BR'));
    await close(t, app);
    // The language is saved: a restart keeps it.
    final again = await launch(t, fromDisk: true);
    await tap(t, 'tab-settings', then: k('greeting'));
    expect(textOf('greeting'), 'Olá Asha');
    await tap(t, 'lang-en');
    await waitText(t, 'greeting', 'Hello Asha');
    await close(t, again);
  });

  testWidgets('dark mode: follows the platform, own choice is saved', (t) async {
    final app = await launch(t);
    await tap(t, 'tab-settings', then: k('theme-name'));
    await tap(t, 'dark-system');
    Color background() => (t.widget(k('app-background')) as ColoredBox).color;
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await waitText(t, 'theme-name', 'Theme light (system)');
    expect(background(), const Color(0xFFF6F7F9));
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await waitText(t, 'theme-name', 'Theme dark (system)');
    expect(background(), const Color(0xFF101418));
    await tap(t, 'dark-off');
    await waitText(t, 'theme-name', 'Theme light');
    expect(background(), const Color(0xFFF6F7F9));
    await tap(t, 'dark-on');
    await waitText(t, 'theme-name', 'Theme dark');
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await step(t, const Duration(milliseconds: 200));
    expect(textOf('theme-name'), 'Theme dark');
    await close(t, app);
    final again = await launch(t, fromDisk: true);
    await tap(t, 'tab-settings', then: k('theme-name'));
    expect(textOf('theme-name'), 'Theme dark');
    await tap(t, 'dark-system');
    t.platformDispatcher.clearPlatformBrightnessTestValue();
    await close(t, again);
  });

  testWidgets('snack bars show above the tab bar (SnackClear); the action runs', (t) async {
    final app = await launch(t);
    final before = app.counter.state;
    await tap(t, 'show-snack', then: k('snack-text'));
    expect(app.counter.state, before + 10);
    final snack = t.getRect(k('snack-text'));
    final screen = Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;
    expect(screen.contains(snack.topLeft) && screen.contains(snack.bottomRight - const Offset(1, 1)), isTrue,
        reason: 'snack $snack on screen $screen');
    if (k('tabbar').evaluate().isNotEmpty) {
      final bar = t.getRect(k('tabbar'));
      expect(snack.bottom, lessThanOrEqualTo(bar.top), reason: 'snack $snack, tab bar $bar');
    }
    // The tab bar stays tappable while the snack bar is up.
    await tap(t, 'tab-forms', then: k('draft-field'));
    await tap(t, 'tab-home', then: k('count'));
    await t.tap(find.text('Undo'));
    await step(t, const Duration(milliseconds: 300));
    expect(app.counter.state, before);
    await waitGone(t, k('snack-text'), limit: const Duration(seconds: 8));
    // Snack bars queue: the second shows after the first.
    await tap(t, 'show-snack', then: k('snack-text'));
    app.nav.snack('second');
    await step(t, const Duration(milliseconds: 300));
    expect(find.text('second'), findsNothing);
    app.nav.hideSnack();
    await waitFor(t, find.text('second'));
    app.nav.closeOverlays();
    await waitGone(t, find.text('second'));
    await close(t, app);
  });

  testWidgets('LuciaLogOverlay: open, level and text filter, share, clear, close', (t) async {
    final app = await launch(t);
    await tap(t, 'inc');
    await tap(t, 'inc');
    Lucia.logger.w('e2e warning line');
    await tap(t, 'lucia-log-open', then: k('lucia-log-list'));
    // Text search.
    await type(t, 'lucia-log-search', 'e2e warning');
    await step(t, const Duration(milliseconds: 300));
    expect(find.textContaining('e2e warning line'), findsWidgets);
    await tap(t, 'lucia-log-Share');
    await step(t, const Duration(milliseconds: 200));
    expect(app.sharedLog.peek, contains('e2e warning line'));
    // Level filter: errors and up hide the warning.
    await tap(t, 'lucia-log-E');
    await step(t, const Duration(milliseconds: 200));
    expect(find.textContaining('e2e warning line'), findsNothing);
    await tap(t, 'lucia-log-T');
    await type(t, 'lucia-log-search', '');
    await tap(t, 'lucia-log-Clear');
    await waitFor(t, find.text('No lines'));
    await tap(t, 'lucia-log-Close');
    await waitGone(t, k('lucia-log-search'));
    expect(k('lucia-log-open'), findsOneWidget);
    expect(k('count'), findsOneWidget);
    await close(t, app);
  });

  testWidgets('persistence across a restart: storage reopened from disk, encrypted values, clear all', (t) async {
    final app = await launch(t);
    final opens = app.opens.peek;
    app.counter.add(40 - app.counter.peek);
    await tap(t, 'inc');
    await tap(t, 'inc');
    app.notes
      ..clear()
      ..addAll(['kept one', 'kept two']);
    await tap(t, 'tab-settings', then: k('secret-save'));
    await tap(t, 'secret-save');
    await waitText(t, 'secret-state', 'Secret set');
    await close(t, app);

    // What is really stored is sealed by CipherStorage.
    final inner = KitchenApp.innerStorage!;
    final raw = inner.read('ks.secret');
    expect(raw, isA<String>());
    expect(raw! as String, startsWith(r'$lucia.enc1:'));
    expect(raw as String, isNot(contains('top-secret-value')));
    final file = await t.runAsync(rawStateFile);
    if (!isWeb) {
      expect(file, isNotNull);
      expect(file, contains('ks.secret'));
      expect(file, isNot(contains('top-secret-value')));
      expect(file, isNot(contains('kept one')));
    }
    // A wrong key reads nothing (authenticated decrypt).
    final errors = <String>[];
    final wrong = CipherStorage(
      inner: inner,
      cipher: TestOnlyCipher('another key'),
      onError: (key, _) => errors.add(key),
    );
    expect(wrong.read('ks.secret'), isNull);
    expect(errors, ['ks.secret']);

    final again = await launch(t, fromDisk: true);
    expect(textOf('count'), 'Count 42');
    expect(textOf('opens'), 'Opens ${opens + 1}');
    expect(textOf('note-0'), 'kept one');
    expect(textOf('note-1'), 'kept two');
    expect(again.secret.peek, 'top-secret-value');
    // Clear everything saved: the next start is a fresh install.
    await tap(t, 'tab-settings', then: k('clear-all'));
    await tap(t, 'clear-all');
    await close(t, again);
    final fresh = await launch(t, fromDisk: true);
    expect(textOf('count'), 'Count 0');
    expect(textOf('opens'), 'Opens 1');
    expect(textOf('note-count'), '0 notes');
    expect(fresh.secret.peek, '');
    await close(t, fresh);
  });

  testWidgets('Restore/RestoreStores: a draft survives a system restore', (t) async {
    final app = await launch(t);
    await tap(t, 'tab-forms', then: k('draft-field'));
    await type(t, 'draft-field', 'unsent words');
    await waitText(t, 'draft-value', 'Draft: unsent words');
    await t.restartAndRestore();
    await waitFor(t, k('draft-value'));
    expect(textOf('draft-value'), 'Draft: unsent words');
    await close(t, app);
  });

  testWidgets('size and orientation change: layout follows, state is kept', (t) async {
    final app = await launch(t);
    app.counter.add(5);
    final dpr = t.view.devicePixelRatio;
    t.view.physicalSize = const Size(390, 844) * dpr;
    await waitFor(t, k('tabbar'));
    t.view.physicalSize = const Size(1400, 900) * dpr;
    await waitFor(t, k('rail'));
    await tap(t, 'tab-settings', then: k('greeting'));
    t.view.physicalSize = const Size(390, 844) * dpr;
    await waitFor(t, k('tabbar'));
    expect(k('greeting'), findsOneWidget);
    t.view.resetPhysicalSize();
    await step(t, const Duration(milliseconds: 300));
    // iPadOS ignores setPreferredOrientations for apps that support
    // multitasking (no UIRequiresFullScreen), so a real rotation can only
    // be forced on phones; the iPad layout switch is covered by the size
    // changes above.
    final iPad = defaultTargetPlatform == TargetPlatform.iOS &&
        MediaQuery.sizeOf(t.element(k('greeting'))).shortestSide >= 600;
    if (mobile && !iPad) {
      // A real rotation of the simulator / emulator.
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft]);
      final end = DateTime.now().add(const Duration(seconds: 12));
      while (MediaQuery.orientationOf(t.element(k('greeting'))) != Orientation.landscape) {
        if (DateTime.now().isAfter(end)) fail('the device did not rotate');
        await step(t, const Duration(milliseconds: 100));
      }
      await step(t, const Duration(milliseconds: 600));
      final size = MediaQuery.sizeOf(t.element(k('greeting')));
      expect(k(size.width >= 700 ? 'rail' : 'tabbar'), findsOneWidget);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      final back = DateTime.now().add(const Duration(seconds: 12));
      while (MediaQuery.orientationOf(t.element(k('greeting'))) != Orientation.portrait) {
        if (DateTime.now().isAfter(back)) fail('the device did not rotate back');
        await step(t, const Duration(milliseconds: 100));
      }
      await SystemChrome.setPreferredOrientations([]);
      await step(t, const Duration(milliseconds: 600));
      final portrait = MediaQuery.sizeOf(t.element(k('greeting')));
      expect(k(portrait.width >= 700 ? 'rail' : 'tabbar'), findsOneWidget);
    }
    await tap(t, 'tab-home', then: k('count'));
    expect(textOf('count'), 'Count ${app.counter.peek}');
    await close(t, app);
  });

  testWidgets('predictive back gesture (Android): follows the finger, cancel keeps, commit pops', (t) async {
    final app = await launch(t);
    await tap(t, 'open-detail', then: k('detail-title'));
    final rest = t.getRect(k('detail-title'));
    await backGesture(t, 'startBackGesture');
    await backGesture(t, 'updateBackGestureProgress', 0.5);
    await step(t, const Duration(milliseconds: 200));
    final mid = t.getRect(k('detail-title'));
    expect(mid, isNot(rest), reason: 'the page moves and shrinks with the gesture');
    // The screen below is drawn during the gesture.
    expect(find.byKey(const ValueKey('count'), skipOffstage: true), findsOneWidget);
    await backGesture(t, 'cancelBackGesture');
    await step(t, const Duration(milliseconds: 600));
    expect(k('detail-title'), findsOneWidget);
    expect(t.getRect(k('detail-title')), rest);
    await backGesture(t, 'startBackGesture');
    await backGesture(t, 'updateBackGestureProgress', 0.7);
    await backGesture(t, 'commitBackGesture');
    await waitGone(t, k('detail-title'));
    await waitText(t, 'last-result', 'Result null');
    await close(t, app);
  }, skip: !android);

  testWidgets('lucia_paths: real data and cache folders, files written there', (t) async {
    final app = await launch(t);
    await tap(t, 'tab-settings', then: k('data-dir'));
    await waitFor(t, find.textContaining('Data folder: /'));
    final dirs = (await t.runAsync(folders))!;
    expect(textOf('data-dir'), 'Data folder: ${dirs.data}');
    expect(dirs.data, isNot(dirs.cache));
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        expect(dirs.data, endsWith('/files'));
        expect(dirs.cache, endsWith('/cache'));
      case TargetPlatform.iOS:
        expect(dirs.data, endsWith('Library/Application Support'));
        expect(dirs.cache, endsWith('Library/Caches'));
      case TargetPlatform.macOS:
        expect(dirs.data, contains('Application Support'));
        expect(dirs.cache, contains('Caches'));
      default:
    }
    expect(await t.runAsync(() => cacheRoundTrip('probe ${dirs.cache}')), 'probe ${dirs.cache}');
    // The state file lives in the data folder.
    expect(await t.runAsync(rawStateFile), isNotNull);
    await close(t, app);
  }, skip: isWeb);
}
