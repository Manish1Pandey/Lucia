// The greeting screen with lucia_grpc + flutter_lucia.
// Task (same in every file): a name field; the SayHello reply for the
// current name and the newest Updates message for it, each with loading
// and error states; a name change and leaving the screen cancel the calls
// on the wire.
import 'package:flutter/material.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';

import '../src/generated/helloworld.pb.dart';

class GreeterClient {
  GreeterClient(this.channel);
  final GrpcChannel channel;

  static final _sayHello = Method<HelloRequest, HelloReply>.proto(
    '/helloworld.Greeter/SayHello',
    HelloReply.fromBuffer,
  );
  static final _updates = Method<HelloRequest, HelloReply>.proto(
    '/helloworld.Greeter/Updates',
    HelloReply.fromBuffer,
  );

  Future<HelloReply> sayHello(HelloRequest r) => channel.unary(_sayHello, r);
  Stream<HelloReply> updates(HelloRequest r) =>
      channel.serverStream(_updates, r);
}

class Greeting extends Store<HelloRequest> {
  Greeting(this.api) : super(HelloRequest()..name = 'Ada');
  final GreeterClient api;
  late final reply = own(GrpcCell(() => state, api.sayHello));
  late final live = own(GrpcStreamCell(() => state, api.updates));
  void rename(String name) => set(HelloRequest()..name = name);
}

Widget greetingScreen(GreeterClient api) => Scope.watch(
  () => Greeting(api),
  (g) => Column(
    children: [
      TextField(onChanged: g.rename),
      g.reply.state.when(
        loading: CircularProgressIndicator.new,
        error: (e) => Text('$e'),
        data: (r) => Text(r.message),
      ),
      g.live.state.when(
        loading: CircularProgressIndicator.new,
        error: (e) => Text('$e'),
        data: (r) => Text(r.message),
      ),
    ],
  ),
);
