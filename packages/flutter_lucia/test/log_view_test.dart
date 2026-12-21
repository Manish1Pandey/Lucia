// FR-46 in-app log view: LuciaLogBuffer, LuciaLogView, LuciaLogOverlay.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const []);
  void add(String item) => action('add', () => set([...state, item]));
}

class UserStore extends Store<String> {
  UserStore() : super('');
  void signIn(String email) => action('signIn', () => set(email));
}

final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');

Widget host(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(800, 600)),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  setUp(() {
    Lucia.env = LuciaEnv.staging;
    Lucia.resetServices();
    Lucia.logger = Logger(level: LogLevel.trace);
  });
  tearDown(Lucia.resetServices);

  group('LuciaLogBuffer', () {
    test('costs nothing until attached; collects lines and changes', () {
      final buffer = LuciaLogBuffer(limit: 3);
      Lucia.logger.i('before');
      expect(buffer.entries, isEmpty);
      expect(Lucia.logger.sinks, isEmpty);
      buffer.attach();
      expect(Lucia.logger.sinks, [buffer]);
      Lucia.logger.i('one');
      CartStore().add('a'); // trace line, shown once
      expect(buffer.entries.map((e) => e.level), [
        LogLevel.info,
        LogLevel.trace,
      ]);
      expect(buffer.entries.last.tag, 'CartStore');
      Lucia.logger
        ..i('two')
        ..i('three');
      expect(buffer.entries.map((e) => e.record?.message), [
        'add: [] -> [a]',
        'two',
        'three',
      ], reason: 'limit keeps the newest');
      buffer.dispose();
      expect(Lucia.logger.sinks, isEmpty);
    });

    test('store changes the log filters out are kept as transitions', () {
      Lucia.logger = Logger(level: LogLevel.info);
      Lucia.redact = (t) => t.replaceAll(_email, '<email>');
      final buffer = LuciaLogBuffer()..attach();
      UserStore().signIn('bob@example.com');
      final entry = buffer.entries.single;
      expect(entry.transition, isNotNull);
      expect(entry.tag, 'UserStore');
      expect(entry.text, contains('TRACE [UserStore] signIn:  -> <email>'));
      buffer.dispose();
    });

    test('attach follows a replaced logger; filtered()', () {
      final buffer = LuciaLogBuffer()..attach();
      final next = Logger(level: LogLevel.debug);
      Lucia.logger = next;
      buffer.attach();
      expect(next.sinks, [buffer]);
      next
        ..d('cache warm')
        ..w('slow frame', data: {'ms': 40});
      expect(
        buffer.filtered(level: LogLevel.warn).single.text,
        contains('slow'),
      );
      expect(buffer.filtered(search: 'CACHE').single.level, LogLevel.debug);
      expect(buffer.tags, isEmpty);
      buffer.dispose();
    });
  });

  group('LuciaLogView', () {
    testWidgets('live list, level filter, search, store filter', (t) async {
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      await t.pumpWidget(host(LuciaLogView(buffer: buffer)));
      expect(find.text('No lines'), findsOneWidget);

      final cart = CartStore()..add('apple');
      Lucia.logger.tagged('net').w('GET /cart slow');
      UserStore().signIn('ann');
      await t.pump();
      expect(find.textContaining('add: [] -> [apple]'), findsOneWidget);
      expect(find.textContaining('GET /cart slow'), findsOneWidget);
      expect(find.textContaining('signIn'), findsOneWidget);

      // Level: warn and up.
      await t.tap(find.byKey(const ValueKey('lucia-log-W')));
      await t.pump();
      expect(find.textContaining('apple'), findsNothing);
      expect(find.textContaining('GET /cart slow'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('lucia-log-T')));
      await t.pump();

      // Store filter.
      await t.tap(find.byKey(const ValueKey('lucia-log-CartStore')));
      await t.pump();
      expect(find.textContaining('apple'), findsOneWidget);
      expect(find.textContaining('signIn'), findsNothing);
      await t.tap(find.byKey(const ValueKey('lucia-log-All')));
      await t.pump();

      // Search.
      await t.enterText(find.byKey(const ValueKey('lucia-log-search')), 'ann');
      await t.pump();
      expect(find.textContaining('signIn'), findsOneWidget);
      expect(find.textContaining('apple'), findsNothing);
      cart.dispose();
    });

    testWidgets('pause freezes the list; resume shows what came', (t) async {
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      await t.pumpWidget(host(LuciaLogView(buffer: buffer)));
      Lucia.logger.i('first');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('lucia-log-Pause')));
      await t.pump();
      Lucia.logger
        ..i('second')
        ..i('third');
      await t.pump(); // lines arrive (one notification for the burst)
      await t.pump(); // the counter is drawn
      expect(find.textContaining('second'), findsNothing);
      expect(find.byKey(const ValueKey('lucia-log-Resume +2')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('lucia-log-Resume +2')));
      await t.pump();
      expect(find.textContaining('second'), findsOneWidget);
      expect(find.textContaining('third'), findsOneWidget);
    });

    testWidgets('share hands over the shown lines; clear empties', (t) async {
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      final shared = <String>[];
      await t.pumpWidget(
        host(LuciaLogView(buffer: buffer, onShare: shared.add)),
      );
      Lucia.logger
        ..d('a line')
        ..e('a failure');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('lucia-log-E')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('lucia-log-Share')));
      await t.pump();
      expect(shared.single, contains('ERROR a failure'));
      expect(shared.single, isNot(contains('a line')));
      await t.tap(find.byKey(const ValueKey('lucia-log-Clear')));
      await t.pump();
      expect(buffer.entries, isEmpty);
      expect(find.text('No lines'), findsOneWidget);
    });

    testWidgets('without onShare, share copies to the clipboard', (t) async {
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await t.pumpWidget(host(LuciaLogView(buffer: buffer)));
      Lucia.logger.i('copy me');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('lucia-log-Share')));
      await t.pump();
      expect(copied, contains('copy me'));
    });

    testWidgets('level chips count their lines', (t) async {
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      await t.pumpWidget(host(LuciaLogView(buffer: buffer)));
      Lucia.logger
        ..i('one')
        ..i('two')
        ..e('three');
      await t.pump();
      expect(find.text('I 2'), findsOneWidget);
      expect(find.text('E 1'), findsOneWidget);
      expect(find.text('W'), findsOneWidget, reason: 'no count when none');
    });

    testWidgets('newest first, and back', (t) async {
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      await t.pumpWidget(host(LuciaLogView(buffer: buffer)));
      Lucia.logger
        ..i('first line')
        ..i('last line');
      await t.pump();
      double y(String text) => t.getTopLeft(find.textContaining(text)).dy;
      expect(y('first line'), lessThan(y('last line')));
      await t.tap(find.byKey(const ValueKey('lucia-log-Newest')));
      await t.pump();
      expect(y('last line'), lessThan(y('first line')));
      await t.tap(find.byKey(const ValueKey('lucia-log-Newest')));
      await t.pump();
      expect(y('first line'), lessThan(y('last line')));
    });

    testWidgets('tap a line to copy it', (t) async {
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      Lucia.redact = (text) => text.replaceAll(_email, '<email>');
      await t.pumpWidget(host(LuciaLogView(buffer: buffer)));
      Lucia.logger
        ..i('other')
        ..w('mail a@b.co bounced');
      await t.pump();
      await t.tap(find.textContaining('bounced'));
      await t.pump();
      expect(copied, matches(RegExp(r'WARN +mail <email> bounced$')));
      expect(find.text('Copied'), findsOneWidget);
    });

    testWidgets('long-press share hands over JSON', (t) async {
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      final shared = <String>[];
      await t.pumpWidget(
        host(LuciaLogView(buffer: buffer, onShare: shared.add)),
      );
      Lucia.logger.i('hello', data: {'n': 1});
      CartStore().add('a');
      await t.pump();
      await t.longPress(find.byKey(const ValueKey('lucia-log-Share')));
      await t.pump();
      final json = jsonDecode(shared.single) as List<Object?>;
      expect(json, hasLength(2));
      expect(json.first, containsPair('message', 'hello'));
      expect(json.first, containsPair('data', {'n': 1}));
      expect(json.last, containsPair('tag', 'CartStore'));
      expect(json.last, containsPair('message', 'add: [] -> [a]'));
    });

    test('a store change the log did not write exports as JSON', () {
      Lucia.logger = Logger(level: LogLevel.info);
      final buffer = LuciaLogBuffer()..attach();
      addTearDown(buffer.dispose);
      CartStore().add('a');
      final json = buffer.entries.single.toJson();
      expect(json['level'], 'trace');
      expect(json['tag'], 'CartStore');
      expect(json['message'], 'add: [] -> [a]');
    });
  });

  group('LuciaLogOverlay', () {
    testWidgets('disabled: just the child, nothing attached', (t) async {
      await t.pumpWidget(
        const LuciaLogOverlay(enabled: false, child: SizedBox(key: Key('app'))),
      );
      expect(find.byKey(const Key('app')), findsOneWidget);
      expect(find.byKey(const ValueKey('lucia-log-open')), findsNothing);
      expect(Lucia.logger.sinks, isEmpty);
    });

    testWidgets('enabled by default in tests (debug); opens and closes', (
      t,
    ) async {
      await t.pumpWidget(
        LuciaLogOverlay(
          onShare: (_) {},
          child: const SizedBox(key: Key('app')),
        ),
      );
      expect(Lucia.logger.sinks, hasLength(1), reason: 'buffer attached');
      Lucia.logger.w('seen in overlay');
      await t.tap(find.byKey(const ValueKey('lucia-log-open')));
      await t.pump();
      expect(find.textContaining('seen in overlay'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('lucia-log-Close')));
      await t.pump();
      expect(find.textContaining('seen in overlay'), findsNothing);
      await t.pumpWidget(const SizedBox());
      expect(Lucia.logger.sinks, isEmpty, reason: 'detached on dispose');
    });

    testWidgets('turning it off drops the buffer', (t) async {
      await t.pumpWidget(const LuciaLogOverlay(child: SizedBox()));
      expect(Lucia.logger.sinks, hasLength(1));
      await t.pumpWidget(
        const LuciaLogOverlay(enabled: false, child: SizedBox()),
      );
      expect(Lucia.logger.sinks, isEmpty);
    });
  });
}
