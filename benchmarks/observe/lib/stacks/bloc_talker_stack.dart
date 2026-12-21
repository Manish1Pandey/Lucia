import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:talker/talker.dart';
import 'package:talker_bloc_logger/talker_bloc_logger.dart';

import '../common.dart';
import 'bloc_app.dart';
import 'talker_common.dart';

// setup:begin
/// talker_bloc_logger's message text is fixed; the record keeps the
/// transition, so the canonical text is built from it.
(String, String)? describeBloc(TalkerData d) => d is BlocStateLog
    ? (
        '${d.bloc.runtimeType}',
        '${(d.transition.event as Named).name}: '
            '${d.transition.currentState} -> ${d.transition.nextState}',
      )
    : null;

/// Analytics is not part of talker: added to its bloc observer.
class AnalyticsBlocObserver extends TalkerBlocObserver {
  AnalyticsBlocObserver(this.t, this.out)
    : super(
        talker: t,
        settings: const TalkerBlocLoggerSettings(printEvents: false),
      );
  final Talker t;
  final Out out;
  @override
  void onTransition(Bloc bloc, Transition transition) {
    super.onTransition(bloc, transition);
    final action = (transition.event as Named).name;
    final params = analyticsFor(action, transition.currentState);
    if (params != null) {
      t.debug('[analytics] event $action $params');
      out.event(action, params);
    }
  }
}
// setup:end

class BlocTalkerStack extends Stack {
  @override
  String get name => 'bloc+talker';
  late CartStore store;
  Talker? talker;

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Bloc.observer = const _NoObserver();
    if (observe) {
      talker = makeTalker(env, out, describeBloc);
      installErrors(talker!);
      Bloc.observer = AnalyticsBlocObserver(talker!, out);
    }
    store = CartStore();
  }

  @override
  Future<void> add(String item) {
    store.add(Add(item));
    return store.drain();
  }

  @override
  Future<void> checkout() {
    store.add(Checkout());
    return store.drain();
  }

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
  Future<void> bench(int n) => store.benchRun(n);
  @override
  Future<void> tearDown() => store.close();
}

class _NoObserver extends BlocObserver {
  const _NoObserver();
}
