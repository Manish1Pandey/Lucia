import 'dart:async';

import 'package:riverpod/riverpod.dart';
import 'package:talker/talker.dart';
import 'package:talker_riverpod_logger/talker_riverpod_logger.dart';

import '../common.dart';
import 'riverpod_app.dart';
import 'talker_common.dart';

// setup:begin
/// RiverpodUpdateLog text is "$provider updated"; the canonical text is
/// built from its fields plus the action name Riverpod does not have.
(String, String)? describeRiverpod(TalkerData d) => d is RiverpodUpdateLog
    ? (
        d.provider.name ?? '${d.provider.runtimeType}',
        '${Actions.current}: ${d.previousValue} -> ${d.newValue}',
      )
    : null;

final class AnalyticsObserver extends TalkerRiverpodObserver {
  AnalyticsObserver(this.t, this.out)
    : super(
        talker: t,
        settings: const TalkerRiverpodLoggerSettings(
          printProviderAdded: false,
          providerUpdatedLevel: LogLevel.verbose,
        ),
      );
  final Talker t;
  final Out out;
  @override
  void didUpdateProvider(ProviderObserverContext c, Object? prev, Object? next) {
    super.didUpdateProvider(c, prev, next);
    final params = analyticsFor(Actions.current, prev);
    if (params != null) {
      t.debug('[analytics] event ${Actions.current} $params');
      out.event(Actions.current, params);
    }
  }
}
// setup:end

class RiverpodTalkerStack extends Stack {
  @override
  String get name => 'riverpod+talker';
  late ProviderContainer container;
  late CartStore store;
  Talker? talker;

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    if (observe) {
      talker = makeTalker(env, out, describeRiverpod);
      installErrors(talker!);
    }
    container = ProviderContainer(
      observers: [if (observe) AnalyticsObserver(talker!, out)],
    );
    container.listen(cartProvider, (_, _) {});
    store = container.read(cartProvider.notifier);
  }

  @override
  Future<void> add(String item) async => store.add(item);
  @override
  Future<void> checkout() async => store.checkout();
  @override
  void info(String m) => talker?.info('[app] $m');
  @override
  void debug(String m) => talker?.debug('[app] $m');
  @override
  void warn(String m) => talker?.warning('[app] $m');
  @override
  void guard(void Function() body) =>
      runZonedGuarded(body, (e, s) => talker!.critical('Uncaught error', e, s));
  @override
  Future<void> bench(int n) async {
    for (var i = 0; i < n; i++) {
      store
        ..add('x')
        ..clear();
    }
  }

  @override
  Future<void> tearDown() async => container.dispose();
}
