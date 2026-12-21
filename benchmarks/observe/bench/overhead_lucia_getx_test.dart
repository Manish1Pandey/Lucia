// Focused re-run of the overhead bench for Lucia and GetX only (same run()
// as overhead_test.dart). Prints min and median of 7 runs per mode.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_observe_comparison/common.dart';
import 'package:lucia_observe_comparison/stacks/getx_stack.dart';
import 'package:lucia_observe_comparison/stacks/lucia_stack.dart';

const n = 20000;

Future<double> run(Stack Function() make, Env? env) async {
  final savedFlutter = FlutterError.onError;
  final savedPlatform = PlatformDispatcher.instance.onError;
  final s = make();
  final out = Out(counting: true);
  await s.setUp(env ?? Env.prod, out, observe: env != null);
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
  test('overhead lucia/getx', () async {
    for (final make in <Stack Function()>[LuciaStack.new, GetxStack.new]) {
      for (final env in <Env?>[null, Env.prod, Env.dev]) {
        await run(make, env);
        final r = [for (var i = 0; i < 7; i++) await run(make, env)]..sort();
        // ignore: avoid_print
        print('RESULT ${make().name} ${env?.name ?? 'baseline'} '
            'min=${r.first.toStringAsFixed(0)} med=${r[3].toStringAsFixed(0)}');
      }
    }
  }, timeout: Timeout.none);
}
