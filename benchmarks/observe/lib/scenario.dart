
import 'package:flutter/foundation.dart';

import 'common.dart';

/// The same user story for every stack.
Future<Out> runScenario(Stack s, Env env) async {
  final out = Out();
  final savedFlutter = FlutterError.onError;
  final savedPlatform = PlatformDispatcher.instance.onError;
  FlutterError.onError = (_) {}; // stands for Flutter's own error output
  PlatformDispatcher.instance.onError = null;
  try {
    await s.setUp(env, out);
    await s.add('apple');
    s.info('signed in as bob@example.com');
    await s.add('bob@example.com');
    s.debug('cache warm');
    await s.checkout();
    s.warn('slow frame');
    await settle();
    FlutterError.onError!(
      FlutterErrorDetails(exception: StateError('flutter-boom'), library: 'demo'),
    );
    await settle();
    PlatformDispatcher.instance.onError!(
      StateError('platform-boom'),
      StackTrace.current,
    );
    await settle();
    s.guard(() => throw StateError('zone-boom'));
    await settle();
    await s.tearDown();
  } finally {
    FlutterError.onError = savedFlutter;
    PlatformDispatcher.instance.onError = savedPlatform;
  }
  return out;
}

/// The required output per environment.
({List<String> lines, List<String> events, List<String> crashes}) expected(
  Env env,
) {
  const all = <(String, String)>[
    ('TRACE', 'CartStore|add: [] -> [apple]'),
    ('INFO', 'app|signed in as <email>'),
    ('TRACE', 'CartStore|add: [apple] -> [apple, <email>]'),
    ('DEBUG', 'app|cache warm'),
    ('TRACE', 'CartStore|checkout: [apple, <email>] -> []'),
    ('DEBUG', 'analytics|event checkout {items: 2}'),
    ('WARN', 'app|slow frame'),
    ('ERROR', '-|Flutter error {library: demo}'),
    ('FATAL', '-|Uncaught error'),
    ('FATAL', '-|Uncaught error'),
  ];
  const order = ['TRACE', 'DEBUG', 'INFO', 'WARN', 'ERROR', 'FATAL'];
  final min = switch (env) {
    Env.dev => 0,
    Env.staging => 2,
    Env.prod => 3,
  };
  final lines = <String>[];
  final crashes = <String>[];
  for (final (level, rest) in all) {
    if (order.indexOf(level) < min) continue;
    lines.add('$level|$rest');
    if (level == 'ERROR' || level == 'FATAL') {
      final crumbs = lines.length <= crumbCount
          ? lines
          : lines.sublist(lines.length - crumbCount);
      final n = crashes.length;
      final error = ['flutter-boom', 'platform-boom', 'zone-boom'][n];
      final reason = n == 0 ? 'Flutter error' : 'Uncaught error';
      crashes.add('${n != 0}|Bad state: $error|$reason|${crumbs.join(' ;; ')}');
    }
  }
  return (
    lines: lines,
    events: ['checkout {items: 2}'],
    crashes: crashes,
  );
}
