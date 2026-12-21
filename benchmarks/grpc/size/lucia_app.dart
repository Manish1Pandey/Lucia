// One unary call with lucia_grpc on dart:io (HTTP/2).
import 'package:lucia_grpc/io.dart';
import 'package:lucia_grpc_comparison/src/generated/bench.pb.dart';

final _unary = Method<Payload, Payload>.proto(
  '/bench.Bench/Unary',
  Payload.fromBuffer,
);

Future<void> main(List<String> args) async {
  final channel = Http2Channel(args.first, port: 50051);
  final request = Payload()..body = args.join().codeUnits;
  final reply = await channel.unary(_unary, request);
  print(reply.body.length);
  await channel.shutdown();
}
