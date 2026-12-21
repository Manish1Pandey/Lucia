// Flutter-web entry: runs the bench before any widget exists (no runApp).
import 'package:lucia_scale_web/harness.dart';
import 'package:lucia_scale_web/holders_flutter.dart';

Future<void> main() async {
  final name = Uri.base.queryParameters['lib'] ?? 'GetX';
  final json = await runBench(name, flutterRow);
  // ignore: avoid_print
  print('BENCH_RESULT $json');
}
