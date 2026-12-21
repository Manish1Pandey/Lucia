// v0.5: FR-45 environment, FR-46 log, FR-47 analytics, FR-48 crashes.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class Recorded extends Analytics {
  final calls = <String>[];
  @override
  void event(String name, [Map<String, Object?> params = const {}]) =>
      calls.add(params.isEmpty ? 'event $name' : 'event $name $params');
  @override
  void screen(String name) => calls.add('screen $name');
  @override
  void user(String? id, [Map<String, Object?> properties = const {}]) =>
      calls.add('user $id');
  @override
  void reset() => calls.add('reset');
}

class Crashes extends CrashReporter {
  final records = <String>[];
  final crumbs = <String>[];
  final contexts = <Map<String, Object?>>[];
  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) {
    records.add('${fatal ? 'fatal' : 'error'} $error ($reason)');
    contexts.add(context);
  }

  @override
  bool get liveBreadcrumbs => true;
  @override
  void breadcrumb(String line) => crumbs.add(line);
  @override
  void user(String? id) => records.add('user $id');
}

class Broken extends CrashReporter {
  @override
  bool get liveBreadcrumbs => true;
  @override
  void breadcrumb(String line) => throw StateError('vendor bug');
}

/// An expected failure, like a wrong password.
class Refused implements Exception, ReportableError {
  const Refused();
  @override
  bool get isBug => false;
}

class Cart extends Store<int> {
  Cart() : super(0);
  void add() {
    set(state + 1);
    track('added_to_cart', {'count': state});
    logger.i('added');
  }

  void fail() => update((_) => throw const FormatException('bad'));
  void refused() => update((_) => throw const Refused());
}

Logger memoryLogger(MemorySink sink, [LogLevel level = LogLevel.trace]) =>
    Logger(level: level, sinks: [sink]);

void main() {
  setUpAll(() => Logger.quietInTests = false);
  tearDownAll(() => Logger.quietInTests = true);
  setUp(() {
    Lucia.env = LuciaEnv.development;
    Lucia.resetServices();
    Lucia.analytics = null;
    Lucia.crashes = null;
    Lucia.logger = Logger(level: LogLevel.off);
  });

  group('FR-45 environment', () {
    test('tests run as development (no define, debug VM)', () {
      expect(LuciaEnv.values.map((e) => e.name), [
        'development',
        'staging',
        'production',
      ]);
      expect(Lucia.env, LuciaEnv.development);
    });

    test('defaults per environment', () {
      final dev = Logger.forEnv(LuciaEnv.development);
      expect(dev.level, LogLevel.trace); // every store change shown
      expect(dev.sinks.single, isA<ConsoleSink>());
      final staging = Logger.forEnv(LuciaEnv.staging);
      expect(staging.level, LogLevel.info);
      expect(staging.sinks.map((s) => s.runtimeType), [
        ConsoleSink,
        MemorySink,
      ]);
      final prod = Logger.forEnv(LuciaEnv.production);
      expect(prod.level, LogLevel.warn);
      expect(prod.sinks, isEmpty);
    });

    test('analytics: off in development, on elsewhere, overridable', () {
      Lucia.env = LuciaEnv.development;
      expect(Lucia.analyticsEnabled, isFalse);
      Lucia.env = LuciaEnv.staging;
      expect(Lucia.analyticsEnabled, isTrue);
      Lucia.analyticsEnabled = false;
      expect(Lucia.analyticsEnabled, isFalse);
      Lucia.env = LuciaEnv.production; // a setting you made is kept
      expect(Lucia.analyticsEnabled, isFalse);
      Lucia.resetServices(); // back to the environment's default
      expect(Lucia.analyticsEnabled, isTrue);
    });
  });

  group('FR-46 log', () {
    test('levels filter; tag, data, error kept', () {
      final sink = MemorySink();
      final log = memoryLogger(sink, LogLevel.info)..d('hidden');
      log.i('shown', data: {'a': 1});
      log.tagged('net').w('slow', error: 'timeout');
      expect(sink.records.map((r) => r.message), ['shown', 'slow']);
      expect(sink.records.first.data, {'a': 1});
      expect(sink.records.last.tag, 'net');
      expect(sink.records.last.error, 'timeout');
    });

    test('a lazy message is built only when written', () {
      final sink = MemorySink();
      final log = memoryLogger(sink, LogLevel.info);
      var built = 0;
      log.d(() {
        built++;
        return 'expensive';
      });
      expect(built, 0);
      log.i(() => 'cheap');
      expect(sink.records.single.message, 'cheap');
    });

    test('a tagged logger follows the level of its parent', () {
      final sink = MemorySink();
      final log = memoryLogger(sink, LogLevel.error);
      final net = log.tagged('net');
      net.i('dropped');
      log.level = LogLevel.info;
      net.i('kept');
      expect(sink.records.single.message, 'kept');
    });

    test('off drops everything', () {
      final sink = MemorySink();
      memoryLogger(sink, LogLevel.off).f('nothing');
      expect(sink.records, isEmpty);
    });

    test('record text and JSON', () {
      final r = LogRecord(
        LogLevel.warn,
        'slow',
        tag: 'net',
        data: {'ms': 900, 'obj': Object()},
        time: DateTime(2026, 12, 18, 12, 3, 4, 120),
      );
      expect('$r', startsWith('12:03:04.120 WARN  [net] slow {ms: 900'));
      final json = r.toJson();
      expect(json['level'], 'warn');
      expect((json['data']! as Map)['ms'], 900);
      expect((json['data']! as Map)['obj'], startsWith('Instance of'));
    });

    test('MemorySink keeps the last N', () {
      final sink = MemorySink(limit: 2);
      final log = memoryLogger(sink)
        ..i('1')
        ..i('2')
        ..i('3');
      expect(sink.records.map((r) => r.message), ['2', '3']);
      expect(sink.dump().split('\n'), hasLength(2));
      log.flush();
      expect(() => MemorySink(limit: 0), throwsArgumentError);
    });

    test('ConsoleSink prints, with colours when asked', () {
      final out = <String>[];
      Logger(sinks: [ConsoleSink(output: out.add)]).i('plain');
      Logger(sinks: [ConsoleSink(colors: true, output: out.add)]).e('red');
      expect(out.first, contains('INFO  plain'));
      expect(out.last, startsWith('\x1B[31m'));
      expect(out.last, endsWith('\x1B[0m'));
    });

    test('a failing sink does not stop the others', () {
      final good = MemorySink();
      final errors = <Object>[];
      runZonedGuarded(() {
        Logger(sinks: [_ThrowingSink(), good]).i('x');
      }, (e, _) => errors.add(e));
      expect(good.records, hasLength(1));
      expect(errors.single, isA<StateError>());
    });

    test(
      'BatchSink sends full batches, on interval, and keeps failures',
      () async {
        final sent = <List<String>>[];
        var failing = true;
        final sink = BatchSink(
          size: 2,
          interval: const Duration(milliseconds: 30),
          keep: 3,
          send: (batch) async {
            if (failing) throw StateError('offline');
            sent.add([for (final r in batch) r.message]);
          },
        );
        final log = Logger(sinks: [sink])
          ..i('a')
          ..i('b'); // full batch: send fails, kept
        await Future<void>.delayed(Duration.zero);
        expect(sink.waiting, 2);
        log
          ..i('c')
          ..i('d'); // over keep: the oldest is dropped
        await Future<void>.delayed(Duration.zero);
        expect(sink.waiting, 3);
        failing = false;
        await sink.flush();
        expect(sent, [
          ['b', 'c', 'd'],
        ]);
        log.i('e'); // partial batch: sent after the interval
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(sent.last, ['e']);
        log
          ..i('f')
          ..i('g'); // full batch: sent at once, before the interval
        await Future<void>.delayed(Duration.zero);
        expect(sent.last, ['f', 'g']);
        await sink.close();
      },
    );

    test('in a store, logger is tagged with the store type', () {
      final sink = MemorySink();
      Lucia.logger = memoryLogger(sink, LogLevel.info);
      Cart().add();
      expect(sink.records.last.tag, 'Cart');
      expect(sink.records.last.message, 'added');
    });

    test('store changes are trace lines', () {
      final sink = MemorySink();
      Lucia.logger = memoryLogger(sink);
      Cart().add();
      expect(
        sink.records.map((r) => '${r.level.name} ${r.tag} ${r.message}'),
        contains('trace Cart add: 0 -> 1'),
      );
    });
  });

  group('FR-47 analytics', () {
    test('track sends when enabled and logs at debug', () {
      final sink = MemorySink();
      Lucia.logger = memoryLogger(sink, LogLevel.debug);
      final a = Recorded();
      Lucia.analytics = a;
      Lucia.env = LuciaEnv.staging;
      Cart().add();
      expect(a.calls, ['event added_to_cart {count: 1}']);
      expect(
        sink.records.map((r) => r.message),
        contains('event added_to_cart'),
      );
    });

    test('in development events are only logged', () {
      final a = Recorded();
      Lucia.analytics = a;
      Lucia.track('opened');
      expect(a.calls, isEmpty);
    });

    test('Mutation(event:) sends started / done / failed', () async {
      final a = Recorded();
      Lucia.env = LuciaEnv.production;
      Lucia.analytics = a;
      final pay = Mutation<int>(event: 'pay');
      await pay.run(() => 1);
      await pay.run(() => throw const FormatException('declined'));
      expect(a.calls, [
        'event pay_started',
        'event pay_done',
        'event pay_started',
        'event pay_failed {error: FormatException}',
      ]);
    });

    test(
      'MultiAnalytics forwards every call; one broken vendor is skipped',
      () {
        final a = Recorded();
        final b = Recorded();
        final errors = <Object>[];
        runZonedGuarded(() {
          MultiAnalytics([a, _BrokenAnalytics(), b])
            ..event('x')
            ..screen('Home')
            ..user('u1')
            ..reset();
        }, (e, _) => errors.add(e));
        const all = ['event x', 'screen Home', 'user u1', 'reset'];
        expect(a.calls, all);
        expect(b.calls, all);
        expect(errors, hasLength(4));
      },
    );
  });

  group('FR-48 crash reporting', () {
    test('an error that is not a bug is a warning, not a crash report', () {
      final c = Crashes();
      final sink = MemorySink();
      Lucia.crashes = c;
      Lucia.logger = memoryLogger(sink, LogLevel.warn);
      final cart = Cart();
      expect(cart.refused, throwsA(isA<Refused>()));
      expect(c.records, isEmpty);
      expect(sink.records.single.level, LogLevel.warn);
      expect(sink.records.single.message, 'refused failed');
    });

    test('store errors are recorded with store and method, and logged', () {
      final c = Crashes();
      final sink = MemorySink();
      Lucia.crashes = c;
      Lucia.logger = memoryLogger(sink, LogLevel.error);
      final cart = Cart();
      expect(cart.fail, throwsFormatException);
      expect(c.records.single, 'error FormatException: bad (Cart.fail failed)');
      expect(c.contexts.single, {'store': 'Cart', 'method': 'fail'});
      expect(sink.records.single.level, LogLevel.error);
      expect(sink.records.single.tag, 'Cart');
    });

    test('log lines and store changes become breadcrumbs', () {
      final c = Crashes();
      Lucia.logger = Logger(level: LogLevel.warn);
      Lucia.crashes = c;
      Lucia.logger.w('low disk');
      Cart().add();
      expect(c.crumbs.first, contains('WARN  low disk'));
      expect(c.crumbs, contains('Cart.add'));
    });

    test('fatal lines are recorded as fatal', () {
      final c = Crashes();
      Lucia.logger = Logger(level: LogLevel.warn);
      Lucia.crashes = c;
      Lucia.logger.f('db corrupt', error: StateError('broken'));
      expect(c.records.single, startsWith('fatal Bad state: broken'));
    });

    test('recordError records once and logs', () {
      final c = Crashes();
      final sink = MemorySink();
      Lucia.logger = memoryLogger(sink, LogLevel.error);
      Lucia.crashes = c;
      Lucia.recordError('boom', StackTrace.current, reason: 'sync failed');
      Lucia.recordError('dead', StackTrace.current, fatal: true);
      expect(c.records, ['error boom (sync failed)', 'fatal dead (null)']);
      expect(sink.records.map((r) => r.level), [
        LogLevel.error,
        LogLevel.fatal,
      ]);
    });

    test(
      'MultiCrashReporter forwards; a broken vendor never breaks the app',
      () {
        final a = Crashes();
        final errors = <Object>[];
        runZonedGuarded(() {
          Lucia.crashes = MultiCrashReporter([Broken(), a]);
          Lucia.logger = Logger(level: LogLevel.info);
          Lucia.logger.i('hello');
          Cart().add();
          Lucia.crashes!.user('u1');
          Lucia.crashes!.record('x', StackTrace.current);
        }, (e, _) => errors.add(e));
        expect(a.crumbs.first, contains('hello'));
        expect(a.records, ['user u1', 'error x (null)']);
        expect(errors, everyElement(isA<StateError>()));
      },
    );

    test('nothing set: a store change builds no transition for services', () {
      // No observer, log, trace level or crashes: changes stay on the fast
      // path. Behaviour check: the change works and nothing is recorded.
      final cart = Cart()..add();
      expect(cart.state, 1);
    });
  });
}

class _ThrowingSink extends LogSink {
  @override
  void write(LogRecord record) => throw StateError('sink bug');
}

class _BrokenAnalytics extends Analytics {
  @override
  void event(String name, [Map<String, Object?> params = const {}]) =>
      throw StateError('x');
  @override
  void screen(String name) => throw StateError('x');
  @override
  void user(String? id, [Map<String, Object?> properties = const {}]) =>
      throw StateError('x');
  @override
  void reset() => throw StateError('x');
}
