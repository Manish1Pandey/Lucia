// grpc_web.dart inside a Lucia app (see lucia_bits.dart).
import 'lucia_bits.dart';
import 'package:grpc/grpc_web.dart';
import 'package:lucia_grpc_comparison/src/generated/bench.pbgrpc.dart';

Future<void> main(List<String> args) async {
  await luciaWork(args.length);
  final channel = GrpcWebClientChannel.xhr(Uri.parse('https://example.com'));
  final request = Payload()..body = args.join().codeUnits;
  final reply = await BenchClient(channel).unary(request);
  print(reply.body.length);
  await channel.shutdown();
}
