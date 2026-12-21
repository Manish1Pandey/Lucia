// The package:grpc Dart server both clients are measured against.
//
//   server [isolates]   prints "port <n>", serves until stdin closes
//
// Several isolates share the port (`shared: true`); each client process
// uses one connection, so it talks to one isolate, and its LastCancel call
// reads that isolate's stamp.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:grpc/grpc.dart';
import 'package:lucia_grpc_comparison/src/generated/bench.pbgrpc.dart';

final class BenchService extends BenchServiceBase {
  int _lastCancel = 0;
  final Map<int, Payload> _bodies = {};

  @override
  Future<Payload> unary(ServiceCall call, Payload request) async => request;

  @override
  Stream<Payload> serverStream(ServiceCall call, StreamRequest request) async* {
    final body = _bodies[request.size] ??= Payload()
      ..body = (Uint8List(request.size)..fillRange(0, request.size, 7));
    for (var i = 0; i < request.count; i++) {
      yield body;
    }
  }

  @override
  Stream<Payload> pingPong(ServiceCall call, Stream<Payload> request) =>
      request;

  @override
  Future<Payload> sleep(ServiceCall call, SleepRequest request) async {
    await Future<void>.delayed(Duration(milliseconds: request.ms));
    return Payload();
  }

  @override
  Stream<Payload> hold(ServiceCall call, SleepRequest request) {
    late final StreamController<Payload> out;
    out = StreamController<Payload>(
      onCancel: () {
        _lastCancel = DateTime.now().microsecondsSinceEpoch;
      },
    );
    return out.stream;
  }

  @override
  Future<Stamp> lastCancel(ServiceCall call, Payload request) async =>
      Stamp()..micros = Int64(_lastCancel);
}

Future<void> serve(int port) async {
  final server = Server.create(services: [BenchService()]);
  await server.serve(address: InternetAddress.loopbackIPv4, port: port, shared: true);
}

Future<void> main(List<String> args) async {
  final isolates = args.isEmpty ? 4 : int.parse(args.first);
  final first = Server.create(services: [BenchService()]);
  await first.serve(address: InternetAddress.loopbackIPv4, port: 0, shared: true);
  final port = first.port!;
  for (var i = 1; i < isolates; i++) {
    await Isolate.spawn(serve, port);
  }
  stdout.writeln('port $port');
  await stdin.drain<void>();
  exit(0);
}
