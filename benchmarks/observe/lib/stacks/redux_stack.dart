import 'dart:async';

import 'package:logging/logging.dart';
import 'package:redux/redux.dart';

import '../common.dart';
import 'logging_common.dart';

class Add implements Named {
  Add(this.item);
  final String item;
  @override
  String get name => 'add';
}

class Clear implements Named {
  @override
  String get name => 'clear';
}

class Checkout implements Named {
  @override
  String get name => 'checkout';
}

List<String> cartReducer(List<String> state, dynamic action) =>
    switch (action) {
      Add(:final item) => [...state, item],
      Clear() || Checkout() => const [],
      _ => state,
    };

// setup:begin
/// Redux's hook is middleware; the logging one is added in development.
final _log = Logger('CartStore');

void _logChange(
  Store<List<String>> store,
  dynamic action,
  NextDispatcher next,
) {
  final prev = store.state;
  next(action);
  _log.finest(() => '${(action as Named).name}: $prev -> ${store.state}');
}

List<Middleware<List<String>>> middlewareFor(Env env) => [
  if (env == Env.dev) _logChange,
];
// setup:end

class ReduxStack extends Stack {
  @override
  String get name => 'redux+logging';
  late Store<List<String>> store;
  late StreamSubscription<List<String>> listen;
  Observe? o;
  final _app = Logger('app');

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Logger.root.level = Level.OFF;
    if (observe) o = Observe(env, out)..install();
    store = Store<List<String>>(
      cartReducer,
      initialState: const [],
      middleware: observe ? middlewareFor(env) : const [],
      syncStream: true,
    );
    listen = store.onChange.listen((_) {});
  }

  @override
  Future<void> add(String item) async => store.dispatch(Add(item));
  @override
  Future<void> checkout() async {
    final count = store.state.length;
    store.dispatch(Checkout());
    track('checkout', {'items': count});
  }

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
        ..dispatch(Add('x'))
        ..dispatch(Clear());
    }
  }

  @override
  Future<void> tearDown() async {
    await listen.cancel();
    await store.teardown();
    await o?.close();
  }
}
