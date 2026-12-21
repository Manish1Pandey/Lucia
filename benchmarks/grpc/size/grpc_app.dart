// One unary call with package:grpc on dart:io (HTTP/2).
import 'package:grpc/grpc.dart';
import 'package:lucia_grpc_comparison/src/generated/bench.pbgrpc.dart';

Future<void> main(List<String> args) async {
  final channel = ClientChannel(args.first, port: 50051);
  final request = Payload()..body = args.join().codeUnits;
  final reply = await BenchClient(channel).unary(request);
  print(reply.body.length);
  await channel.shutdown();
}
