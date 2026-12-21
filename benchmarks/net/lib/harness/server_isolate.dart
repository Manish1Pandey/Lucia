// Runs TestServer in its own isolate so client and server do not share an
// event loop during benchmarks.
import 'dart:isolate';

import 'server.dart';

Future<(String, Isolate)> spawnServer() async {
  final port = ReceivePort();
  final iso = await Isolate.spawn(_main, port.sendPort);
  final url = await port.first as String;
  return (url, iso);
}

Future<void> _main(SendPort out) async {
  final s = await TestServer.start();
  out.send(s.baseUrl);
}
