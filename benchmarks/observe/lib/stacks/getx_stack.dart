import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../common.dart';

// setup:begin
/// Get.log is `void Function(String text, {bool isError})`: no levels, no
/// tags, no state-change hook. Everything below is hand-written.
const _order = ['TRACE', 'DEBUG', 'INFO', 'WARN', 'ERROR', 'FATAL'];
const _min = {Env.dev: 0, Env.staging: 2, Env.prod: 3};

abstract final class Log {
  static int min = 99;
  static void at(String level, String tag, Object message) {
    if (_order.indexOf(level) < min) return;
    final text = message is String Function() ? message() : '$message';
    Get.log('$level|$tag|${redact(text)}', isError: _order.indexOf(level) >= 4);
  }
}

class Observe {
  Observe(Env env, this.out) {
    Log.min = _min[env]!;
    Get.log = (text, {isError = false}) {
      // GetX's own lines ("Instance X has been created") use the same
      // channel with no level: keep only ours.
      if (!_order.contains(text.split('|').first)) return;
      ring.add(text);
      if (out.counting) {
        out.count++;
        return;
      }
      out.lines.add(text);
    };
  }
  final Out out;
  final ring = Ring();

  void install() {
    FlutterError.onError = (d) {
      Log.at('ERROR', '-', 'Flutter error {library: ${d.library}}');
      out.crash(false, d.exception, 'Flutter error', ring.items);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      onZoneError(e, s);
      return true;
    };
  }

  void onZoneError(Object e, StackTrace s) {
    Log.at('FATAL', '-', 'Uncaught error');
    out.crash(true, e, 'Uncaught error', ring.items);
  }
}

/// State-change log + analytics, by hand around each action.
mixin Logged<T> on GetxController {
  Rx<T> get rx;
  static Out? out;
  void act(String action, void Function() body) {
    final prev = rx.value;
    body();
    final next = rx.value;
    if (identical(prev, next) || out == null) return;
    Log.at('TRACE', '$runtimeType', () => '$action: $prev -> $next');
    if (action == 'checkout') {
      final params = {'items': (prev as List).length};
      Log.at('DEBUG', 'analytics', 'event $action $params');
      out!.event(action, params);
    }
  }
}
// setup:end

class CartStore extends GetxController with Logged<List<String>> {
  @override
  final rx = Rx<List<String>>(const []);

  void add(String item) => act('add', () => rx.value = [...rx.value, item]);
  void clear() => act('clear', () => rx.value = const []);
  void checkout() => act('checkout', () => rx.value = const []);
}

class GetxStack extends Stack {
  @override
  String get name => 'getx';
  late CartStore store;
  Observe? o;

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Log.min = 99;
    Logged.out = null;
    if (observe) {
      o = Observe(env, out)..install();
      Logged.out = out;
    }
    store = Get.put(CartStore());
  }

  @override
  Future<void> add(String item) async => store.add(item);
  @override
  Future<void> checkout() async => store.checkout();
  @override
  void info(String m) => Log.at('INFO', 'app', m);
  @override
  void debug(String m) => Log.at('DEBUG', 'app', m);
  @override
  void warn(String m) => Log.at('WARN', 'app', m);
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
    await Get.delete<CartStore>(force: true);
    Get.log = defaultLogWriterCallback;
    Log.min = 99;
  }
}
