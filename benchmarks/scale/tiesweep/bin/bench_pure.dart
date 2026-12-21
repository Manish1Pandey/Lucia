import 'package:lucia/lucia.dart' show LogLevel, LogSink, Logger, Lucia;
import 'package:lucia_scale_web/harness.dart';
import 'package:lucia_scale_web/holders_pure.dart';

Future<void> main() async {
  final q = Uri.base.queryParameters;
  final name = q['lib'] ?? 'Lucia';
  // ?log=info / ?log=trace: replace the default logger (no sinks), to see
  // which logger level the debug-build cost depends on.
  switch (q['log']) {
    case 'info':
      Lucia.logger = Logger(level: LogLevel.info);
    case 'trace':
      Lucia.logger = Logger(level: LogLevel.trace);
    case 'tracesink':
      // A real consumer (a sink that drops the line): names are needed.
      Lucia.logger = Logger(
        level: LogLevel.trace,
        sinks: [LogSink.callback((_) {})],
      );
  }
  final json = await runBench(name, pureRow);
  // ignore: avoid_print
  print('BENCH_RESULT $json');
}
