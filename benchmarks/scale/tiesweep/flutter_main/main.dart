// Flutter-web entry: runs the bench before any widget exists (no runApp).
import 'package:lucia_scale_web/harness.dart';
import 'package:lucia_scale_web/holders_flutter.dart';

Future<void> main() async {
  final q = Uri.base.queryParameters;
  final name = q['lib'] ?? 'GetX';
  final pair = q['pair'];
  final json = pair != null
      ? await runPaired(pair.split(','), flutterRow,
          pairs: int.parse(q['pp'] ?? '40'))
      : await runBench(name, flutterRow);
  // ignore: avoid_print
  print('BENCH_RESULT $json');
}
