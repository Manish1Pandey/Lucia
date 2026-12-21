import 'dart:io';
import 'package:grpc/grpc.dart' as g;
import 'package:lucia_grpc/io.dart' as l;
import 'package:lucia_grpc_comparison/src/generated/bench.pbgrpc.dart';
Future<void> main(List<String> a) async {
  final port = int.parse(a[0]);
  final ch = g.ClientChannel('127.0.0.1', port: port, options: const g.ChannelOptions(credentials: g.ChannelCredentials.insecure()));
  final api = BenchClient(ch);
  final lc = l.Http2Channel('127.0.0.1', port: port, security: const l.ChannelSecurity.insecure());
  final m = l.Method<StreamRequest, Payload>.proto('/bench.Bench/ServerStream', Payload.fromBuffer);
  for (final (n, size) in [(500, 1024), (1000, 1024), (2000, 1024), (20000, 16), (50000, 16), (2000, 256), (8000,256)]) {
    var sw = Stopwatch()..start();
    var got = 0;
    await for (final _ in api.serverStream(StreamRequest()..count = n..size = size)) { got++; }
    print('grpc n=$n size=$size got=$got ${sw.elapsedMilliseconds} ms');
    sw = Stopwatch()..start(); got = 0;
    await for (final _ in lc.serverStream(m, StreamRequest()..count = n..size = size)) { got++; }
    print('lucia n=$n size=$size got=$got ${sw.elapsedMilliseconds} ms');
  }
  await ch.shutdown(); await lc.terminate(); exit(0);
}
