import 'dart:io';
import 'dart:typed_data';
import 'package:grpc/grpc.dart' as g;
import 'package:lucia_grpc/io.dart' as l;
import 'package:lucia_grpc_comparison/src/generated/bench.pbgrpc.dart';
// mem_diag <port> <client> <mode: recv|echo|send>
Future<void> main(List<String> a) async {
  final port = int.parse(a[0]);
  final mode = a[2];
  final base = ProcessInfo.currentRss;
  Future<Payload> Function(Payload) unary;
  Stream<Payload> Function(StreamRequest) stream;
  if (a[1] == 'grpc') {
    final ch = g.ClientChannel('127.0.0.1', port: port, options: const g.ChannelOptions(credentials: g.ChannelCredentials.insecure()));
    final api = BenchClient(ch);
    unary = api.unary; stream = api.serverStream;
  } else {
    final ch = l.Http2Channel('127.0.0.1', port: port, security: const l.ChannelSecurity.insecure(), options: const l.CallOptions(maxReceiveMessageBytes: 64 << 20));
    final m = l.Method<Payload, Payload>.proto('/bench.Bench/Unary', Payload.fromBuffer);
    final s = l.Method<StreamRequest, Payload>.proto('/bench.Bench/ServerStream', Payload.fromBuffer);
    unary = (p) => ch.unary(m, p); stream = (r) => ch.serverStream(s, r);
  }
  await unary(Payload());
  for (var i = 0; i < 5; i++) {
    if (mode == 'recv') {
      await stream(StreamRequest()..count = 1..size = 10000000).drain<void>();
    } else {
      await unary(Payload()..body = Uint8List(10000000));
    }
  }
  print('${a[1]} $mode growth ${((ProcessInfo.maxRss - base) / 1e6).toStringAsFixed(1)} MB');
  exit(0);
}
