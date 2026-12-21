// What any Lucia app already has: a store, an async store and a log line.
// Used by the *_in_lucia apps, so their difference is the gRPC client alone.
import 'package:lucia/lucia.dart';

Future<void> luciaWork(int n) async {
  final count = Cell(0)..value = n;
  final reply = AsyncCell<int>();
  await reply.load(() => count.value + 1);
  Lucia.logger.log(LogLevel.info, 'loaded ${reply.state.data}');
}
