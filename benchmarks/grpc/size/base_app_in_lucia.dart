// base_app.dart inside a Lucia app (see lucia_bits.dart).
import 'lucia_bits.dart';
import 'package:lucia_grpc_comparison/src/generated/bench.pb.dart';

Future<void> main(List<String> args) async {
  await luciaWork(args.length);
  final request = Payload()..body = args.join().codeUnits;
  final reply = await Future.value(Payload.fromBuffer(request.writeToBuffer()));
  print(reply.body.length);
}
