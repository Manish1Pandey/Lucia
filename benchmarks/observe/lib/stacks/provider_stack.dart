import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../common.dart';
import 'logging_common.dart';

// setup:begin
/// ChangeNotifier (Provider) has no observer: each action logs its change.
mixin Logged<T> on ChangeNotifier {
  T get state;
  set state(T value);
  late final _log = Logger('$runtimeType');

  void act(String action, T Function(T) change) {
    final prev = state;
    state = change(prev);
    _log.finest(() => '$action: $prev -> $state');
    notifyListeners();
  }
}
// setup:end

class CartStore extends ChangeNotifier with Logged<List<String>> {
  @override
  List<String> state = const [];

  void add(String item) => act('add', (s) => [...s, item]);
  void clear() => act('clear', (_) => const []);
  void checkout() {
    final items = state.length;
    act('checkout', (_) => const []);
    track('checkout', {'items': items});
  }
}

class ProviderStack extends Stack {
  @override
  String get name => 'provider+logging';
  late CartStore store;
  Observe? o;
  final _app = Logger('app');

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Logger.root.level = Level.OFF;
    if (observe) o = Observe(env, out)..install();
    store = CartStore()..addListener(() {});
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
    await o?.close();
    store.dispose();
  }
}
