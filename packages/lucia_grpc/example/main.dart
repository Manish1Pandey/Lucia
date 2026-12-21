// Calls the gRPC "hello world" Greeter: `dart run example/main.dart`.
// ignore_for_file: avoid_print
//
// Start any Greeter server on localhost:50051 first (for example the one
// in grpc.io's quick start for your language). Real apps use the message
// classes protoc generates; the two small classes below have the same API
// (`writeToBuffer`, `fromBuffer`) so this file runs on its own.
import 'dart:convert';
import 'dart:typed_data';

import 'package:lucia_grpc/io.dart';

/// helloworld.HelloRequest { string name = 1; }
class HelloRequest {
  /// The name to greet.
  String name = '';

  /// The protobuf bytes (what generated messages have).
  Uint8List writeToBuffer() {
    final text = utf8.encode(name);
    return Uint8List.fromList([10, text.length, ...text]); // short names
  }
}

/// helloworld.HelloReply { string message = 1; }
class HelloReply {
  HelloReply._(this.message);

  /// Reads the protobuf bytes (what generated messages have).
  factory HelloReply.fromBuffer(List<int> bytes) => HelloReply._(
    bytes.length > 2 ? utf8.decode(bytes.sublist(2, 2 + bytes[1])) : '',
  );

  /// The greeting.
  final String message;
}

/// The client: one `Method` and one line per RPC.
class GreeterClient {
  /// A client on [channel].
  GreeterClient(this.channel);

  /// The connection.
  final GrpcChannel channel;

  static final _sayHello = Method<HelloRequest, HelloReply>.proto(
    '/helloworld.Greeter/SayHello',
    HelloReply.fromBuffer,
  );

  /// Greets.
  Future<HelloReply> sayHello(HelloRequest request, {CallOptions? options}) =>
      channel.unary(_sayHello, request, options: options);
}

Future<void> main() async {
  final channel = Http2Channel(
    'localhost',
    port: 50051,
    security: const ChannelSecurity.insecure(),
  );
  try {
    final reply = await GreeterClient(channel).sayHello(
      HelloRequest()..name = 'Ada',
      options: const CallOptions(timeout: Duration(seconds: 5)),
    );
    print(reply.message);
  } on GrpcError catch (e) {
    print('call failed: ${e.codeName} ${e.message ?? ''}');
  } finally {
    await channel.shutdown();
  }
}
