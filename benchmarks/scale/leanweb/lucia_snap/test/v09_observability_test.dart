// Observability: redaction hook, lazy breadcrumbs, env defaults that log
// store changes, env / resetServices semantics, callback services,
// runGuarded.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');
String hideEmails(String text) => text.replaceAll(_email, '<email>');

class Cart extends Store<List<String>> {
  Cart() : super(const []);
  void add(String item) => action('add', () => set([...state, item]));
  void plain(String item) => set([...state, item]);
}

/// Records crash calls; breadcrumbs pushed live.
class RecordingCrashes extends CrashReporter {
  final errors =
      <
        ({
          Object error,
          bool fatal,
          String? reason,
          Map<String, Object?> context,
        })
      >[];
  final breadcrumbs = <String>[];
  @override
  bool get liveBreadcrumbs => true;
  @override
  void breadcrumb(String line) => breadcrumbs.add(line);
  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) => errors.add((
    error: error,
    fatal: fatal,
    reason: reason,
    context: context,
  ));
}

class RecordingAnalytics extends Analytics {
  final events = <(String, Map<String, Object?>)>[];
  @override
  void event(String name, [Map<String, Object?> params = const {}]) =>
      events.add((name, params));
}

/// Counts how often it is turned into text.
class Probe {
  Probe(this.id);
  final int id;
  static int formatted = 0;
  @override
  String toString() {
    formatted++;
    return 'Probe($id)';
  }

  @override
  bool operator ==(Object other) => other is Probe && other.id == id;
  @override
  int get hashCode => id;
}

class ProbeStore extends Store<Probe> {
  ProbeStore() : super(Probe(0));
  void next() => action('next', () => set(Probe(state.id + 1)));
}

class Observed extends LuciaObserver {
  final transitions = <Transition<Object?>>[];
  @override
  void onTransition(Transition<Object?> transition) =>
      transitions.add(transition);
}

void main() {
  setUpAll(() => Logger.quietInTests = false);
  tearDownAll(() => Logger.quietInTests = true);
  setUp(() {
    Lucia.env = LuciaEnv.development;
    Lucia.resetServices();
    Lucia.logger = Logger(level: LogLevel.off);
    Probe.formatted = 0;
  });
  tearDown(() {
    Lucia.resetServices();
    Lucia.observer = null;
    Lucia.log = null;
  });

  group('redaction hook', () {
    test('applied once, before sinks and breadcrumbs (comparison repro)', () {
      final sunk = <LogRecord>[];
      final crashes = RecordingCrashes();
      Lucia.redact = hideEmails;
      Lucia.logger = Logger(
        level: LogLevel.trace,
        sinks: [LogSink.callback(sunk.add)],
      );
      Lucia.crashes = crashes;
      Cart().add('bob@example.com');
      Lucia.logger.i('signed in', data: {'who': 'bob@example.com', 'n': 1});
      expect(sunk.first.message, 'add: [] -> [<email>]');
      expect(sunk.last.data, {'who': '<email>', 'n': 1});
      // Breadcrumbs are the very same records: nothing unredacted is kept.
      expect(identical(Lucia.breadcrumbs.records.last, sunk.last), isTrue);
      expect(Lucia.breadcrumbs.dump(), isNot(contains('bob@')));
      expect(crashes.breadcrumbs.join(), isNot(contains('bob@')));
    });

    test('nested data, crash reason and context, error text', () {
      final crashes = RecordingCrashes();
      final sink = MemorySink();
      Lucia.redact = hideEmails;
      Lucia.logger = Logger(level: LogLevel.debug, sinks: [sink]);
      Lucia.crashes = crashes;
      Lucia.logger.d(
        'x',
        data: {
          'list': ['a@b.io', 2],
          'map': {'deep': 'c@d.io'},
        },
      );
      expect(sink.records.single.data, {
        'list': ['<email>', 2],
        'map': {'deep': '<email>'},
      });
      Lucia.recordError(
        StateError('owner a@b.io'),
        StackTrace.empty,
        reason: 'sync for a@b.io',
        context: {'user': 'a@b.io'},
      );
      final error = crashes.errors.single;
      expect(error.reason, 'sync for <email>');
      expect(error.context, {'user': '<email>'});
      expect(error.error, isA<StateError>(), reason: 'object kept for type');
      expect(sink.records.last.message, 'sync for <email>');
      expect('${sink.records.last}', isNot(contains('a@b.io')));
      expect(sink.records.last.toJson()['error'], 'Bad state: owner <email>');
    });

    test('analytics parameters', () {
      final analytics = RecordingAnalytics();
      Lucia.analytics = analytics;
      Lucia.analyticsEnabled = true;
      Lucia.redact = hideEmails;
      Lucia.track('invite', {'to': 'a@b.io', 'count': 2});
      expect(analytics.events.single.$2, {'to': '<email>', 'count': 2});
    });

    test('transition exports and toString; stores keep real state', () {
      Lucia.redact = hideEmails;
      final log = Lucia.log = TransitionLog();
      final cart = Cart()..add('a@b.io');
      expect(cart.state, ['a@b.io']);
      expect(log.entries.single.next, ['a@b.io']);
      expect(log.toJson().single['next'], ['<email>']);
      expect('${log.entries.single}', 'Cart.add: [] -> [<email>]');
    });
  });

  group('breadcrumbs', () {
    test('a filtered store change builds no text and no transition', () {
      Lucia.logger = Logger(level: LogLevel.warn);
      Lucia.crashes = CrashReporter.callback((_) {});
      final store = ProbeStore();
      for (var i = 0; i < 10; i++) {
        store.next();
      }
      expect(Probe.formatted, 0);
      final crumbs = Lucia.breadcrumbs.records;
      expect(crumbs, hasLength(10));
      expect(crumbs.first.tag, 'ProbeStore');
      expect(crumbs.first.message, 'next: changed');
      expect(crumbs.first.level, LogLevel.trace);
      expect(Probe.formatted, 0, reason: 'states are never kept');
    });

    test('collection cells: no snapshot, still a crumb', () {
      Lucia.logger = Logger(level: LogLevel.warn);
      Lucia.crashes = CrashReporter.callback((_) {});
      ListCell<String>()
        ..add('a')
        ..add('b');
      expect(Lucia.breadcrumbs.records.map((r) => r.tag), [
        'ListCell<String>',
        'ListCell<String>',
      ]);
    });

    test('limit keeps the newest; stateChanges: false keeps lines only', () {
      Lucia.logger = Logger(level: LogLevel.info);
      Lucia.crashes = CrashReporter.callback((_) {});
      Lucia.breadcrumbs = Breadcrumbs(limit: 3, stateChanges: false);
      final cart = Cart();
      for (var i = 0; i < 5; i++) {
        Lucia.logger.i('line $i');
        cart.add('$i');
      }
      expect(Lucia.breadcrumbs.records.map((r) => r.message), [
        'line 2',
        'line 3',
        'line 4',
      ]);
      Lucia.breadcrumbs.clear();
      expect(Lucia.breadcrumbs.length, 0);
      expect(() => Breadcrumbs(limit: 0), throwsArgumentError);
    });

    test('nothing is kept without a crash reporter', () {
      Lucia.logger = Logger(level: LogLevel.info);
      Lucia.logger.i('x');
      Cart().add('y');
      expect(Lucia.breadcrumbs.length, 0);
    });

    test('CrashReporter.callback gets reason, context and breadcrumbs', () {
      final reports = <CrashReport>[];
      final crumbs = <List<String>>[];
      Lucia.logger = Logger(level: LogLevel.warn);
      Lucia.crashes = CrashReporter.callback((r) {
        reports.add(r);
        crumbs.add([for (final b in r.breadcrumbs) b.message]);
      });
      Lucia.logger.w('slow');
      Cart().add('x');
      Lucia.recordError('boom', StackTrace.empty, fatal: true, reason: 'why');
      expect(reports.single.fatal, isTrue);
      expect(reports.single.reason, 'why');
      expect(crumbs.single, ['slow', 'add: changed', 'why']);
    });

    test('live breadcrumbs: text pushed as it happens, also via Multi', () {
      final live = RecordingCrashes();
      final lazy = _LazyCrashes();
      Lucia.logger = Logger(level: LogLevel.warn);
      Lucia.crashes = MultiCrashReporter([live, lazy]);
      expect(Lucia.crashes!.liveBreadcrumbs, isTrue);
      Lucia.logger.w('low disk');
      Cart().add('x');
      expect(live.breadcrumbs.first, contains('WARN  low disk'));
      expect(live.breadcrumbs.last, 'Cart.add');
      expect(lazy.crumbs, isEmpty);
    });

    test('screen views become breadcrumbs when debug is off', () {
      Lucia.logger = Logger(level: LogLevel.warn);
      Lucia.crashes = CrashReporter.callback((_) {});
      Lucia.screen('Home');
      expect(Lucia.breadcrumbs.records.single.message, 'screen Home');
    });
  });

  group('lazy store-change reporting', () {
    test('a trace line is built from the states only when written', () {
      final sink = MemorySink();
      Lucia.logger = Logger(level: LogLevel.trace, sinks: [sink]);
      ProbeStore().next();
      expect(sink.records.single.message, 'next: Probe(0) -> Probe(1)');
      expect(Probe.formatted, 2);
    });

    test('each state is turned into text once across changes', () {
      final sink = MemorySink();
      Lucia.redact = hideEmails;
      Lucia.logger = Logger(level: LogLevel.trace, sinks: [sink]);
      final store = ProbeStore()
        ..next()
        ..next()
        ..next();
      expect(sink.records.map((r) => r.message), [
        'next: Probe(0) -> Probe(1)',
        'next: Probe(1) -> Probe(2)',
        'next: Probe(2) -> Probe(3)',
      ]);
      expect(Probe.formatted, 4, reason: 'not 6: previous text reused');
      // Another store in between: correct text, formatted again.
      final other = ProbeStore()..next();
      store.next();
      expect(sink.records.last.message, 'next: Probe(3) -> Probe(4)');
      expect(Probe.formatted, 8);
      other.dispose();
      store.dispose();
    });

    test('a changed redact hook is not served stale text', () {
      final sink = MemorySink();
      Lucia.logger = Logger(level: LogLevel.trace, sinks: [sink]);
      final cart = Cart()..add('a@b.io');
      Lucia.redact = hideEmails;
      cart.add('c');
      expect(sink.records.last.message, 'add: [<email>] -> [<email>, c]');
    });

    test('observers still get full transitions next to crumbs', () {
      final observed = Observed();
      Lucia.observer = observed;
      Lucia.logger = Logger(level: LogLevel.warn);
      Lucia.crashes = CrashReporter.callback((_) {});
      Cart().add('x');
      expect(observed.transitions.single.method, 'add');
      expect(observed.transitions.single.next, ['x']);
      expect(Lucia.breadcrumbs.records.single.message, 'add: changed');
    });

    test('addObserver works next to Lucia.observer; removeObserver', () {
      final main = Observed();
      final extra = Observed();
      Lucia.observer = main;
      Lucia.addObserver(extra);
      Cart().add('x');
      Lucia.removeObserver(extra);
      Cart().add('y');
      expect(main.transitions, hasLength(2));
      expect(extra.transitions, hasLength(1));
    });

    test('an added observer alone turns reporting on', () {
      final extra = Observed();
      Lucia.addObserver(extra);
      addTearDown(() => Lucia.removeObserver(extra));
      Cart().plain('x');
      expect(extra.transitions.single.next, ['x']);
    });
  });

  group('env and resetServices', () {
    test('env applies defaults to what you did not set', () {
      Lucia.resetServices();
      Lucia.env = LuciaEnv.staging;
      expect(Lucia.logger.level, LogLevel.info);
      Lucia.env = LuciaEnv.production;
      expect(Lucia.logger.level, LogLevel.warn);
      expect(Lucia.analyticsEnabled, isTrue);
      Lucia.env = LuciaEnv.development;
      expect(Lucia.logger.level, LogLevel.trace);
      expect(Lucia.analyticsEnabled, isFalse);
    });

    test('a logger you set is kept by env; resetServices restores', () {
      final mine = Logger(level: LogLevel.error);
      Lucia.logger = mine;
      Lucia.env = LuciaEnv.staging;
      expect(Lucia.logger, same(mine));
      Lucia.resetServices();
      expect(Lucia.logger, isNot(same(mine)));
      expect(Lucia.logger.level, LogLevel.info); // staging default
    });

    test('resetServices clears vendors, redact, breadcrumbs', () {
      Lucia.analytics = RecordingAnalytics();
      Lucia.crashes = RecordingCrashes();
      Lucia.redact = hideEmails;
      Lucia.breadcrumbs = Breadcrumbs(limit: 2);
      Lucia.resetServices();
      expect(Lucia.analytics, isNull);
      expect(Lucia.crashes, isNull);
      expect(Lucia.redact, isNull);
      expect(Lucia.breadcrumbs.limit, 100);
      expect(Lucia.env, LuciaEnv.development, reason: 'env kept');
    });

    test('switching env to development turns store-change logs on', () {
      Lucia.env = LuciaEnv.production;
      Lucia.resetServices();
      Lucia.logger.sinks.add(MemorySink());
      Lucia.env = LuciaEnv.development;
      final sink = MemorySink();
      Lucia.logger.sinks
        ..clear()
        ..add(sink);
      Cart().add('x');
      expect(sink.records.single.message, 'add: [] -> [x]');
    });
  });

  group('callbacks and zones', () {
    test('Analytics.callback forwards each call; missing ones do nothing', () {
      final calls = <String>[];
      final a =
          Analytics.callback(
              event: (n, p) => calls.add('event $n $p'),
              screen: (n) => calls.add('screen $n'),
              user: (id, p) => calls.add('user $id'),
              reset: () => calls.add('reset'),
            )
            ..event('e', {'a': 1})
            ..screen('S')
            ..user('u')
            ..reset();
      expect(calls, ['event e {a: 1}', 'screen S', 'user u', 'reset']);
      expect(a, isA<Analytics>());
      const Analytics.callback()
        ..event('x')
        ..reset();
    });

    test('CrashReporter.callback user', () {
      final users = <String?>[];
      CrashReporter.callback((_) {}, user: users.add).user('u1');
      expect(users, ['u1']);
    });

    test('runGuarded records uncaught zone errors as fatal', () async {
      final reports = <CrashReport>[];
      Lucia.crashes = CrashReporter.callback(reports.add);
      Lucia.runGuarded(() => scheduleMicrotask(() => throw StateError('z')));
      await Future<void>.delayed(Duration.zero);
      expect(reports.single.fatal, isTrue);
      expect(reports.single.reason, 'Uncaught error');
      expect(Lucia.runGuarded(() => 7), 7);
    });
  });
}

class _LazyCrashes extends CrashReporter {
  final crumbs = <String>[];
  @override
  void breadcrumb(String line) => crumbs.add(line);
}
