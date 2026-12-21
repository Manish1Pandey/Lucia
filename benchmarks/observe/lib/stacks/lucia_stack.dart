import 'package:flutter_lucia/flutter_lucia.dart';

import '../common.dart';

// ---- app code (not counted) ----
class CartStore extends Store<List<String>> {
  CartStore() : super(const []);

  void add(String item) => action('add', () => set([...state, item]));
  void clear() => action('clear', () => set(const []));
  void checkout() => action('checkout', () {
    final items = state.length;
    set(const []);
    track('checkout', {'items': items});
  });
}

// setup:begin
String _level(LogRecord r) => r.level.name.toUpperCase();
String _text(LogRecord r) =>
    r.data == null || r.data!.isEmpty ? r.message : '${r.message} ${r.data}';
String _canon(LogRecord r) => '${_level(r)}|${r.tag ?? '-'}|${_text(r)}';

void install(Env env, Out out) {
  // Env presets: development = trace, staging = info, production = warn.
  Lucia.env = switch (env) {
    Env.dev => LuciaEnv.development,
    Env.staging => LuciaEnv.staging,
    Env.prod => LuciaEnv.production,
  };
  Lucia.logger.sinks
    ..clear()
    ..add(LogSink.callback((r) => out.line(_level(r), r.tag ?? '-', _text(r))));
  Lucia.redact = redact;
  Lucia.analytics = Analytics.callback(event: out.event);
  Lucia.analyticsEnabled = true; // dev default is "log only"
  Lucia.breadcrumbs = Breadcrumbs(limit: crumbCount, stateChanges: false);
  // Crash sink: the report's breadcrumbs are Lucia's own (already redacted).
  Lucia.crashes = CrashReporter.callback(
    (r) => out.crash(r.fatal, r.error, r.reason ?? '${r.error}', [
      for (final b in r.breadcrumbs) _canon(b),
    ]),
  );
  catchErrors();
}

void guardZone(void Function() body) => Lucia.runGuarded(body);
// setup:end

class LuciaStack extends Stack {
  @override
  String get name => 'lucia';
  late CartStore store;
  late Logger app;

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    // Test glue: under `flutter test` development defaults to `debug`
    // (store changes left out) unless quietInTests is off; this study
    // needs the dev trace lines, as an app run in debug mode prints them.
    Logger.quietInTests = false;
    Lucia.env = LuciaEnv.production;
    Lucia.resetServices();
    // Test glue: catchErrors() installs once per process.
    // ignore: invalid_use_of_visible_for_testing_member
    debugResetCatchErrors();
    if (observe) {
      install(env, out);
    } else {
      Lucia.logger = Logger(level: LogLevel.off); // baseline: nothing on
    }
    app = Lucia.logger.tagged('app');
    store = CartStore();
  }

  @override
  Future<void> add(String item) async => store.add(item);
  @override
  Future<void> checkout() async => store.checkout();
  @override
  void info(String m) => app.i(m);
  @override
  void debug(String m) => app.d(m);
  @override
  void warn(String m) => app.w(m);
  @override
  void guard(void Function() body) => guardZone(body);

  @override
  Future<void> bench(int n) async {
    for (var i = 0; i < n; i++) {
      store
        ..add('x')
        ..clear();
    }
  }

  @override
  Future<void> tearDown() async {
    store.dispose();
    Lucia.resetServices();
    Lucia.logger = Logger(level: LogLevel.off);
  }
}
