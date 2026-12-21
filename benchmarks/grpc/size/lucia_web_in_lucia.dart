// lucia_web.dart inside a Lucia app (see lucia_bits.dart).
import 'lucia_bits.dart';
import 'package:lucia_grpc/lucia_grpc.dart';
import 'package:lucia_grpc_comparison/src/generated/bench.pb.dart';

final _unary = Method<Payload, Payload>.proto(
  '/bench.Bench/Unary',
  Payload.fromBuffer,
);

Future<void> main(List<String> args) async {
  await luciaWork(args.length);
  final channel = GrpcWebChannel(Uri.parse('https://example.com'));
  final request = Payload()..body = args.join().codeUnits;
  final reply = await channel.unary(_unary, request);
  print(reply.body.length);
  await channel.shutdown();
}
