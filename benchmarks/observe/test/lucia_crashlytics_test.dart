// Lucia's crash breadcrumbs, the redaction hook, the dev default level and
// the user-written Crashlytics adapter.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_observe_comparison/common.dart';
import 'package:lucia_observe_comparison/fakes/firebase_fakes.dart';
import 'package:lucia_observe_comparison/stacks/lucia_crashlytics_adapter.dart';
import 'package:lucia_observe_comparison/stacks/lucia_stack.dart';
import 'package:lucia_test/lucia_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpFirebaseFakes);
  setUp(() {
    CrashlyticsCalls.clear();
    Lucia.resetServices();
  });
  tearDown(() {
    Logger.quietInTests = true;
    Lucia.resetServices();
    Lucia.logger = Logger(level: LogLevel.off);
  });

  test('prod: filtered state changes still become crumbs; redacted once', () {
    Lucia.logger = Logger(level: LogLevel.warn);
    Lucia.redact = redact;
    Lucia.crashes = crashlyticsReporter(); // no redaction in the adapter
    final cart = CartStore()..add('bob@example.com');
    Lucia.logger.w('slow frame for bob@example.com');
    Lucia.recordError(StateError('x'), StackTrace.current, fatal: true);
    final logs = CrashlyticsCalls.errors.single.logs;
    expect(logs.first, 'CartStore.add'); // a crumb although trace is off
    expect(logs[1], endsWith('WARN  slow frame for <email>'));
    expect(logs[2], contains('FATAL Bad state: x'));
    expect(logs.join(), isNot(contains('bob@')));
    cart.dispose();
  });

  test('Lucia.redact covers sinks and crash breadcrumbs alike', () {
    final crashes = RecordingCrashes();
    final sunk = <String>[];
    Lucia.logger = Logger(
      level: LogLevel.trace,
      sinks: [LogSink.callback((r) => sunk.add(r.message))],
    );
    Lucia.redact = redact;
    Lucia.crashes = crashes;
    final cart = CartStore()..add('bob@example.com');
    Lucia.recordError(StateError('y'), StackTrace.current);
    expect(sunk.first, 'add: [] -> [<email>]');
    expect(crashes.breadcrumbs.first, endsWith('TRACE [CartStore] add: [] -> [<email>]'));
    expect(crashes.breadcrumbs.join(), isNot(contains('bob@')));
    cart.dispose();
  });

  test('dev default: info (quiet); trace when quietInTests is off', () {
    Lucia.env = LuciaEnv.development;
    expect(Lucia.logger.level, LogLevel.info); // quiet default (owner choice)
    Logger.quietInTests = false;
    Lucia.resetServices();
    expect(Lucia.logger.level, LogLevel.trace); // every store change
    final memory = MemorySink();
    Lucia.logger.sinks
      ..clear()
      ..add(memory);
    final cart = CartStore()..add('x');
    expect(memory.records.single.message, 'add: [] -> [x]');
    cart.dispose();
    Lucia.env = LuciaEnv.production;
  });

  test('redact() is the shared hook', () {
    expect(redact('a b@c.io z'), 'a <email> z');
  });
}
