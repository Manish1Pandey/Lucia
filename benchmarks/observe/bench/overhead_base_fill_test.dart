// Row 48 fill (2026-12-21): base cost per state change with no logging set
// up, one stack per process (--dart-define=STACK=<name>), same run() as
// overhead_test.dart. Prints min and median of 9 runs.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_observe_comparison/common.dart';
import 'package:lucia_observe_comparison/stacks/all.dart';

const n = 20000;
const stackName = String.fromEnvironment('STACK', defaultValue: 'lucia');

Future<double> run(Stack Function() make) async {
  final savedFlutter = FlutterError.onError;
  final savedPlatform = PlatformDispatcher.instance.onError;
  final s = make();
  await s.setUp(Env.prod, Out(counting: true), observe: false);
  await s.bench(200);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(prepareStacks);
  test('base $stackName', () async {
    final make = stacks.firstWhere((m) => m().name == stackName);
    await run(make);
    final r = [for (var i = 0; i < 9; i++) await run(make)]..sort();
    // ignore: avoid_print
    print('BASE $stackName min=${r.first.toStringAsFixed(1)} '
        'med=${r[4].toStringAsFixed(1)}');
  }, timeout: Timeout.none);
}
