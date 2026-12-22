// Per-process AOT bench of the observability cost per state change: the
// same stores, install code and sinks as lib/stacks/lucia_stack.dart and
// lib/stacks/riverpod_logging_stack.dart, without Flutter, compiled AOT.
// Usage: dart compile exe bin/bench.dart -o bench && ./bench <stack> <rounds>
//   stack: lucia | riverpod (sink formats, redacts and rings each line, as
//   the harness does) | riverpod_nofmt (sink counts only: the harness before
//   2026-12-19, which skipped redaction while counting) | mobx | signals |
//   redux (fill 2026-12-21: same install as lib/stacks/mobx_stack.dart,
//   signals_stack.dart, redux_stack.dart; their state-change hook - spy,
//   SignalsObserver, middleware - is set in dev only, as those stacks do)
// Each round runs baseline, prod and dev back to back (order rotated),
// n iterations of add('x') + clear() each; prints per-round ns/change and
// paired overheads (mode - baseline of the same round).
import 'dart:io';

import 'package:lucia/lucia.dart' as l;
import 'package:logging/logging.dart' as lg;
import 'package:mobx/mobx.dart' as mx;
import 'package:redux/redux.dart' as rx;
import 'package:riverpod/riverpod.dart';
import 'package:signals_core/signals_core.dart' as sg;

const n = 20000;

final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');
String redact(String text) => text.replaceAll(_email, '<email>');

int count = 0;
void line(String level, String tag, String message) => count++;
void event(String name, Map<String, Object?> params) => count++;

class Ring {
  final _items = <String>[];
  void add(String line) {
    if (_items.length == 3) _items.removeAt(0);
    _items.add(line);
  }
}

enum Mode { base, prod, dev }

// ---------------- Lucia (same install as lib/stacks/lucia_stack.dart) ----
class LCart extends l.Store<List<String>> {
  LCart() : super(const []);
  void add(String item) => action('add', () => set([...state, item]));
  void clear() => action('clear', () => set(const []));
}

String _level(l.LogRecord r) => r.level.name.toUpperCase();
String _text(l.LogRecord r) =>
    r.data == null || r.data!.isEmpty ? r.message : '${r.message} ${r.data}';

void luciaInstall(Mode m) {
  l.Logger.quietInTests = false;
  l.Lucia.env = l.LuciaEnv.production;
  l.Lucia.resetServices();
  if (m == Mode.base) {
    l.Lucia.logger = l.Logger(level: l.LogLevel.off);
    return;
  }
  l.Lucia.env = m == Mode.dev ? l.LuciaEnv.development : l.LuciaEnv.production;
  l.Lucia.logger.sinks
    ..clear()
    ..add(l.LogSink.callback((r) => line(_level(r), r.tag ?? '-', _text(r))));
  l.Lucia.redact = redact;
  l.Lucia.analytics = l.Analytics.callback(event: event);
  l.Lucia.analyticsEnabled = true;
  l.Lucia.breadcrumbs = l.Breadcrumbs(limit: 3, stateChanges: false);
  l.Lucia.crashes = l.CrashReporter.callback((r) => count++);
}

double luciaRun(Mode m, int iters) {
  luciaInstall(m);
  final s = LCart();
  for (var i = 0; i < 200; i++) {
    s
      ..add('x')
      ..clear();
  }
  final sw = Stopwatch()..start();
  for (var i = 0; i < iters; i++) {
    s
      ..add('x')
      ..clear();
  }
  sw.stop();
  s.dispose();
  l.Lucia.resetServices();
  l.Lucia.logger = l.Logger(level: l.LogLevel.off);
  return sw.elapsedMicroseconds * 1000 / (2 * iters);
}

// ---------------- riverpod + logging (lib/stacks/riverpod_logging_stack) --
abstract final class Actions {
  static String current = '<none>';
  static R run<R>(String name, R Function() body) {
    final before = current;
    current = name;
    try {
      return body();
    } finally {
      current = before;
    }
  }
}

class RCart extends Notifier<List<String>> {
  @override
  List<String> build() => const [];
  void add(String item) => Actions.run('add', () => state = [...state, item]);
  void clear() => Actions.run('clear', () => state = const []);
}

final cartProvider =
    NotifierProvider<RCart, List<String>>(RCart.new, name: 'CartStore');

Map<String, Object?>? analyticsFor(String action, Object? before) =>
    action == 'checkout' ? {'items': (before as List).length} : null;

final _min = {
  Mode.dev: lg.Level.FINEST,
  Mode.prod: lg.Level.WARNING,
};
final _names = {
  lg.Level.FINEST: 'TRACE',
  lg.Level.FINE: 'DEBUG',
  lg.Level.INFO: 'INFO',
  lg.Level.WARNING: 'WARN',
  lg.Level.SEVERE: 'ERROR',
  lg.Level.SHOUT: 'FATAL',
};

/// [fair]: the sink formats, redacts and rings every line before counting,
/// as the bench's contract says (the harness skipped both when counting).
class Observe {
  Observe(Mode m, this.fair) {
    lg.Logger.root.level = _min[m];
    sub = lg.Logger.root.onRecord.listen(_write);
  }
  final bool fair;
  final ring = Ring();
  late final dynamic sub;
  void _write(lg.LogRecord r) {
    if (!fair) {
      count++;
      return;
    }
    final tag = r.loggerName.isEmpty ? '-' : r.loggerName;
    final line = '${_names[r.level]}|$tag|${redact(r.message)}';
    ring.add(line);
    count++;
  }
}

final class LogObserver extends ProviderObserver {
  final _analytics = lg.Logger('analytics');
  @override
  void didUpdateProvider(ProviderObserverContext c, Object? prev, Object? next) {
    final action = Actions.current;
    lg.Logger(c.provider.name ?? '${c.provider.runtimeType}')
        .finest(() => '$action: $prev -> $next');
    final params = analyticsFor(action, prev);
    if (params != null) {
      _analytics.fine('event $action $params');
      event(action, params);
    }
  }
}

double riverpodRun(Mode m, int iters, bool fair) {
  lg.Logger.root.level = lg.Level.OFF;
  final o = m == Mode.base ? null : Observe(m, fair);
  final c = ProviderContainer(observers: [if (o != null) LogObserver()]);
  c.listen(cartProvider, (_, _) {});
  final s = c.read(cartProvider.notifier);
  for (var i = 0; i < 200; i++) {
    s
      ..add('x')
      ..clear();
  }
  final sw = Stopwatch()..start();
  for (var i = 0; i < iters; i++) {
    s
      ..add('x')
      ..clear();
  }
  sw.stop();
  o?.sub.cancel();
  c.dispose();
  lg.Logger.root.level = lg.Level.OFF;
  return sw.elapsedMicroseconds * 1000 / (2 * iters);
}

// ---------------- fill 2026-12-21: mobx / signals / redux + logging --------
// The sink, levels and redaction are the riverpod `Observe` above (fair).
lg.Logger _cartLog = lg.Logger('CartStore');

class MCart {
  final items = mx.Observable<List<String>>(const [], name: 'CartStore');
  void add(String item) =>
      mx.runInAction(() => items.value = [...items.value, item], name: 'add');
  void clear() => mx.runInAction(() => items.value = const [], name: 'clear');
}

mx.Dispose? mobxSpy() {
  mx.mainContext.config = mx.mainContext.config.clone(isSpyEnabled: true);
  var action = '<none>';
  return mx.mainContext.spy((e) {
    if (e is mx.ActionSpyEvent) action = e.name;
    if (e is mx.ObservableValueSpyEvent && !e.isEnd) {
      lg.Logger(e.name).finest(() => '$action: ${e.oldValue} -> ${e.newValue}');
    }
  });
}

double mobxRun(Mode m, int iters) {
  lg.Logger.root.level = lg.Level.OFF;
  final o = m == Mode.base ? null : Observe(m, true);
  final stop = m == Mode.dev ? mobxSpy() : null;
  final s = MCart();
  final r = mx.reaction((_) => s.items.value, (_) {});
  for (var i = 0; i < 200; i++) {
    s
      ..add('x')
      ..clear();
  }
  final sw = Stopwatch()..start();
  for (var i = 0; i < iters; i++) {
    s
      ..add('x')
      ..clear();
  }
  sw.stop();
  r();
  stop?.call();
  mx.mainContext.config = mx.mainContext.config.clone(isSpyEnabled: false);
  o?.sub.cancel();
  lg.Logger.root.level = lg.Level.OFF;
  return sw.elapsedMicroseconds * 1000 / (2 * iters);
}

class SignalsLog extends sg.SignalsObserver {
  final _last = Expando<Object>();
  @override
  void onSignalCreated<T>(sg.Signal<T> instance, T value) =>
      _last[instance] = value;
  @override
  void onSignalUpdated<T>(sg.Signal<T> instance, T value) {
    final prev = _last[instance];
    _last[instance] = value;
    lg.Logger(instance.name ?? 'signal')
        .finest(() => '${Actions.current}: $prev -> $value');
  }

  @override
  void onComputedCreated<T>(sg.Computed<T> instance) {}
  @override
  void onComputedUpdated<T>(sg.Computed<T> instance, T value) {}
}

class SCart {
  final items = sg.signal<List<String>>(
    const [],
    options: const sg.SignalOptions(name: 'CartStore'),
  );
  void add(String item) =>
      Actions.run('add', () => items.value = [...items.value, item]);
  void clear() => Actions.run('clear', () => items.value = const []);
}

final sg.SignalsObserver? signalsDefault = sg.SignalsObserver.instance;

double signalsRun(Mode m, int iters) {
  lg.Logger.root.level = lg.Level.OFF;
  final o = m == Mode.base ? null : Observe(m, true);
  if (m == Mode.dev) sg.SignalsObserver.instance = SignalsLog();
  final s = SCart();
  final stopEffect = sg.effect(() => s.items.value);
  for (var i = 0; i < 200; i++) {
    s
      ..add('x')
      ..clear();
  }
  final sw = Stopwatch()..start();
  for (var i = 0; i < iters; i++) {
    s
      ..add('x')
      ..clear();
  }
  sw.stop();
  stopEffect();
  sg.SignalsObserver.instance = signalsDefault;
  o?.sub.cancel();
  lg.Logger.root.level = lg.Level.OFF;
  return sw.elapsedMicroseconds * 1000 / (2 * iters);
}

abstract interface class Named {
  String get name;
}

class XAdd implements Named {
  XAdd(this.item);
  final String item;
  @override
  String get name => 'add';
}

class XClear implements Named {
  @override
  String get name => 'clear';
}

List<String> cartReducer(List<String> s, dynamic a) => switch (a) {
  XAdd(:final item) => [...s, item],
  XClear() => const [],
  _ => s,
};

void logChange(rx.Store<List<String>> store, dynamic action, rx.NextDispatcher next) {
  final prev = store.state;
  next(action);
  _cartLog.finest(() => '${(action as Named).name}: $prev -> ${store.state}');
}

double reduxRun(Mode m, int iters) {
  lg.Logger.root.level = lg.Level.OFF;
  final o = m == Mode.base ? null : Observe(m, true);
  final store = rx.Store<List<String>>(
    cartReducer,
    initialState: const [],
    middleware: [if (m == Mode.dev) logChange],
    syncStream: true,
  );
  final sub = store.onChange.listen((_) {});
  for (var i = 0; i < 200; i++) {
    store
      ..dispatch(XAdd('x'))
      ..dispatch(XClear());
  }
  final sw = Stopwatch()..start();
  for (var i = 0; i < iters; i++) {
    store
      ..dispatch(XAdd('x'))
      ..dispatch(XClear());
  }
  sw.stop();
  sub.cancel();
  store.teardown();
  o?.sub.cancel();
  lg.Logger.root.level = lg.Level.OFF;
  return sw.elapsedMicroseconds * 1000 / (2 * iters);
}

double median(List<double> v) {
  final s = [...v]..sort();
  return s.length.isOdd
      ? s[s.length ~/ 2]
      : (s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2;
}

double q(List<double> v, double p) {
  final s = [...v]..sort();
  return s[((s.length - 1) * p).round()];
}

void main(List<String> args) {
  final stack = args[0];
  final rounds = int.parse(args.length > 1 ? args[1] : '21');
  double run(Mode m) => switch (stack) {
    'lucia' => luciaRun(m, n),
    'riverpod' => riverpodRun(m, n, true),
    'riverpod_nofmt' => riverpodRun(m, n, false),
    'mobx' => mobxRun(m, n),
    'signals' => signalsRun(m, n),
    'redux' => reduxRun(m, n),
    _ => throw ArgumentError(stack),
  };
  for (final m in Mode.values) {
    run(m);
    run(m);
  }
  final t = {for (final m in Mode.values) m: <double>[]};
  final dProd = <double>[], dDev = <double>[];
  for (var r = 0; r < rounds; r++) {
    final order = [...Mode.values];
    for (var k = 0; k < r % 3; k++) {
      order.add(order.removeAt(0));
    }
    final got = <Mode, double>{};
    for (final m in order) {
      got[m] = run(m);
    }
    got.forEach((m, v) => t[m]!.add(v));
    dProd.add(got[Mode.prod]! - got[Mode.base]!);
    dDev.add(got[Mode.dev]! - got[Mode.base]!);
  }
  String f(double v) => v.toStringAsFixed(1);
  stdout.writeln('$stack base ${f(median(t[Mode.base]!))} '
      'prod ${f(median(t[Mode.prod]!))} dev ${f(median(t[Mode.dev]!))} '
      'dprod ${f(median(dProd))} [${f(q(dProd, .25))}..${f(q(dProd, .75))}] '
      'ddev ${f(median(dDev))} [${f(q(dDev, .25))}..${f(q(dDev, .75))}] '
      'count $count');
  if (stack == 'signals') {
    stdout.writeln('signals default observer: ${sg.SignalsObserver.instance}');
  }
}
