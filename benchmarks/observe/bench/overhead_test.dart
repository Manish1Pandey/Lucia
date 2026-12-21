// ignore_for_file: invalid_use_of_protected_member
// ns per state change: no observability (baseline), prod level (state-change
// lines filtered out), dev level (every change formatted, redacted, sunk).
// Median of 5 runs after one warm-up run. Run: flutter test bench/
import 'dart:io';

import 'package:bloc/bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_observe_comparison/common.dart';
import 'package:lucia_observe_comparison/stacks/all.dart';
import 'package:lucia_observe_comparison/stacks/bloc_app.dart';

const n = 20000; // iterations; 2 state changes each

Future<double> run(Stack Function() make, Env? env) async {
  final savedFlutter = FlutterError.onError;
  final savedPlatform = PlatformDispatcher.instance.onError;
  final s = make();
  final out = Out(counting: true);
  await s.setUp(env ?? Env.prod, out, observe: env != null);
  await s.bench(200); // touch every path once
  await settle();
  final sw = Stopwatch()..start();
  await s.bench(n);
  sw.stop();
  await settle();
  await s.tearDown();
  FlutterError.onError = savedFlutter;
  PlatformDispatcher.instance.onError = savedPlatform;
  return sw.elapsedMicroseconds * 1000 / (2 * n);
}

Future<double> median(Stack Function() make, Env? env) async {
  await run(make, env); // warm-up
  final r = [for (var i = 0; i < 5; i++) await run(make, env)]..sort();
  return r[2];
}

/// BLoC's async event dispatch (~35 us here) hides the observer cost, so
/// the BLoC observer path is also timed alone: onTransition called directly.
Future<double> observerOnly(Stack Function() make, Env? env) async {
  final savedFlutter = FlutterError.onError;
  final savedPlatform = PlatformDispatcher.instance.onError;
  final s = make();
  await s.setUp(env ?? Env.prod, Out(counting: true), observe: env != null);
  final bloc = (s as dynamic).store as CartStore;
  final observer = Bloc.observer;
  final add = Transition<CartEvent, List<String>>(
    currentState: const [],
    event: Add('x'),
    nextState: const ['x'],
  );
  final clear = Transition<CartEvent, List<String>>(
    currentState: const ['x'],
    event: Clear(),
    nextState: const [],
  );
  for (var i = 0; i < 200; i++) {
    observer.onTransition(bloc, add);
  }
  final sw = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    observer
      ..onTransition(bloc, add)
      ..onTransition(bloc, clear);
  }
  sw.stop();
  await settle();
  await s.tearDown();
  FlutterError.onError = savedFlutter;
  PlatformDispatcher.instance.onError = savedPlatform;
  return sw.elapsedMicroseconds * 1000 / (2 * n);
}

Future<double> medianOf(Future<double> Function() f) async {
  await f();
  final r = [for (var i = 0; i < 5; i++) await f()]..sort();
  return r[2];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(prepareStacks);

  test('overhead', () async {
    final rows = <String>[
      '| Option | baseline ns | prod (filtered) ns | prod overhead | dev ns | dev overhead |',
      '|---|---:|---:|---:|---:|---:|',
    ];
    for (final make in stacks) {
      final base = await median(make, null);
      final prod = await median(make, Env.prod);
      final dev = await median(make, Env.dev);
      String f(double v) => v.toStringAsFixed(0);
      rows.add(
        '| ${make().name} | ${f(base)} | ${f(prod)} | +${f(prod - base)} '
        '| ${f(dev)} | +${f(dev - base)} |',
      );
    }
    rows
      ..add('')
      ..add('BLoC observer path alone (onTransition called directly):')
      ..add('')
      ..add('| Option | no observer ns | prod (filtered) ns | dev ns |')
      ..add('|---|---:|---:|---:|');
    for (final make in stacks) {
      if (!make().name.startsWith('bloc')) continue;
      String f(double v) => v.toStringAsFixed(0);
      final none = await medianOf(() => observerOnly(make, null));
      final prod = await medianOf(() => observerOnly(make, Env.prod));
      final dev = await medianOf(() => observerOnly(make, Env.dev));
      rows.add('| ${make().name} | ${f(none)} | ${f(prod)} | ${f(dev)} |');
    }
    final table = rows.join('\n');
    // ignore: avoid_print
    print(table);
    File('results/overhead.md').writeAsStringSync('$table\n');
  }, timeout: Timeout.none);
}
