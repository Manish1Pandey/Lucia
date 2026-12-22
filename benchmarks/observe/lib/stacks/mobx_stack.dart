import 'dart:async';

import 'package:logging/logging.dart';
import 'package:mobx/mobx.dart';

import '../common.dart';
import 'logging_common.dart';

// setup:begin
/// MobX's spy reports each action, then each observable change inside it.
/// Spying is for development: it is turned on only there.
Dispose? install(Env env, Out out, void Function(Observe) keep) {
  keep(Observe(env, out)..install());
  if (env != Env.dev) return null;
  mainContext.config = mainContext.config.clone(isSpyEnabled: true);
  var action = '<none>';
  return mainContext.spy((e) {
    if (e is ActionSpyEvent) action = e.name;
    if (e is ObservableValueSpyEvent && !e.isEnd) {
      Logger(e.name).finest(() => '$action: ${e.oldValue} -> ${e.newValue}');
    }
  });
}
// setup:end

class CartStore {
  final items = Observable<List<String>>(const [], name: 'CartStore');

  void add(String item) =>
      runInAction(() => items.value = [...items.value, item], name: 'add');
  void clear() => runInAction(() => items.value = const [], name: 'clear');
  void checkout() {
    final count = items.value.length;
    runInAction(() => items.value = const [], name: 'checkout');
    track('checkout', {'items': count});
  }
}

class MobxStack extends Stack {
  @override
  String get name => 'mobx+logging';
  late CartStore store;
  late ReactionDisposer listen;
  Observe? o;
  Dispose? stopSpy;
  final _app = Logger('app');

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Logger.root.level = Level.OFF;
    if (observe) stopSpy = install(env, out, (x) => o = x);
    store = CartStore();
    listen = reaction((_) => store.items.value, (_) {});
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
    listen();
    stopSpy?.call();
    mainContext.config = mainContext.config.clone(isSpyEnabled: false);
    await o?.close();
  }
}
