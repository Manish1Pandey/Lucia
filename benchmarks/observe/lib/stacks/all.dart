import '../common.dart';
import '../fakes/firebase_fakes.dart';
import 'bloc_crashlytics_stack.dart';
import 'bloc_logger_stack.dart';
import 'bloc_sentry_stack.dart';
import 'bloc_talker_stack.dart';
import 'getx_stack.dart';
import 'lucia_stack.dart';
import 'mobx_stack.dart';
import 'provider_stack.dart';
import 'redux_stack.dart';
import 'riverpod_logging_stack.dart';
import 'riverpod_talker_stack.dart';
import 'signals_stack.dart';

final List<Stack Function()> stacks = [
  LuciaStack.new,
  BlocLoggerStack.new,
  BlocTalkerStack.new,
  RiverpodLoggingStack.new,
  RiverpodTalkerStack.new,
  GetxStack.new,
  BlocSentryStack.new,
  BlocCrashlyticsStack.new,
  ProviderStack.new,
  MobxStack.new,
  SignalsStack.new,
  ReduxStack.new,
];

/// One-time setup some stacks need (Firebase test host).
Future<void> prepareStacks() => setUpFirebaseFakes();
