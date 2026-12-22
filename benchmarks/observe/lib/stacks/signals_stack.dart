import 'dart:async';

import 'package:logging/logging.dart';
import 'package:signals_core/signals_core.dart';

import '../common.dart';
import 'logging_common.dart';

// setup:begin
/// For libraries without action names: the store records the running one.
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

/// signals' observer gets the new value only: it keeps the last one.
/// The signals docs advise setting it in debug/profile only: dev here.
class LogObserver extends SignalsObserver {
  final _last = Expando<Object>();
  @override
  void onSignalCreated<T>(Signal<T> instance, T value) =>
      _last[instance] = value;
  @override
  void onSignalUpdated<T>(Signal<T> instance, T value) {
    final prev = _last[instance];
    _last[instance] = value;
    Logger(
      instance.name ?? 'signal',
    ).finest(() => '${Actions.current}: $prev -> $value');
  }

  @override
  void onComputedCreated<T>(Computed<T> instance) {}
  @override
  void onComputedUpdated<T>(Computed<T> instance, T value) {}
}

Observe install(Env env, Out out) {
  if (env == Env.dev) SignalsObserver.instance = LogObserver();
  return Observe(env, out)..install();
}
// setup:end

class CartStore {
  final items = signal<List<String>>(
    const [],
    options: const SignalOptions(name: 'CartStore'),
  );

  void add(String item) =>
      Actions.run('add', () => items.value = [...items.value, item]);
  void clear() => Actions.run('clear', () => items.value = const []);
  void checkout() {
    final count = items.value.length;
    Actions.run('checkout', () => items.value = const []);
    track('checkout', {'items': count});
  }
}

class SignalsStack extends Stack {
  @override
  String get name => 'signals+logging';
  late CartStore store;
  late void Function() stopEffect;
  Observe? o;
  SignalsObserver? _default;
  final _app = Logger('app');

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Logger.root.level = Level.OFF;
    _default =
        SignalsObserver.instance; // signals' own default (DevTools in debug)
    if (observe) o = install(env, out);
    store = CartStore();
    stopEffect = effect(() => store.items.value);
  }

  @override
  Future<void> add(String item) async => store.add(item);
  @override
  Future<void> checkout() async => store.checkout();
  @override
  void info(String m) => _app.info(m);
  @override
  void debug(String m) => _app.fine(m);
  @override
  void warn(String m) => _app.warning(m);
  @override
  void guard(void Function() body) => runZonedGuarded(body, o!.onZoneError);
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
    stopEffect();
    SignalsObserver.instance = _default;
    await o?.close();
  }
}
