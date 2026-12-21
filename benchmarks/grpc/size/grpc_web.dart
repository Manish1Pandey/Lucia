// One unary call with package:grpc's gRPC-Web channel (browser XHR).
import 'package:grpc/grpc_web.dart';
import 'package:lucia_grpc_comparison/src/generated/bench.pbgrpc.dart';

Future<void> main(List<String> args) async {
  final channel = GrpcWebClientChannel.xhr(Uri.parse('https://example.com'));
  final request = Payload()..body = args.join().codeUnits;
  final reply = await BenchClient(channel).unary(request);
  print(reply.body.length);
  await channel.shutdown();
}
