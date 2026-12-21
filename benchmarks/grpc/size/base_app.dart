// Baseline: the same protobuf messages and work, no gRPC client.
import 'package:lucia_grpc_comparison/src/generated/bench.pb.dart';

Future<void> main(List<String> args) async {
  final request = Payload()..body = args.join().codeUnits;
  final reply = await Future.value(Payload.fromBuffer(request.writeToBuffer()));
  print(reply.body.length);
}
