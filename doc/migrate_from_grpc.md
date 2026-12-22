<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Moving from package:grpc to lucia_grpc</h1>

<p align="center"><b>From package:grpc to lucia_grpc: the same servers and messages, a new import.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Migration-7A3E9D?style=flat" alt="Migration"> <img src="https://img.shields.io/badge/read-4%20min-1C3C3C" alt="4 min read"></p>

---

**Contents**

- [Mapping](#mapping)
- [1. Dependencies and code generation](#1-dependencies-and-code-generation)
- [2. The client class](#2-the-client-class)
- [3. Options, metadata, deadlines and cancellation](#3-options-metadata-deadlines-and-cancellation)
- [4. Interceptors](#4-interceptors)
- [5. In a screen](#5-in-a-screen)
- [6. In the browser](#6-in-the-browser)
- [What lucia_grpc does not do](#what-lucia_grpc-does-not-do)

`lucia_grpc` is Lucia's own gRPC client. It talks to the same servers,
carries the same protoc-generated messages and uses the same status codes,
so a migration changes the import, the channel and the client class. Call
sites keep their shape: `await client.sayHello(request, options: ...)`.

What you gain: no third-party dependencies (no `http2`, `googleapis_auth`,
`http` or `protobuf` runtime pulled in by the client), calls cancelled when
the store or task that started them is disposed or restarted, logs and
crash reports through `Lucia.logger`, the same channel class on every
platform, and a store for a call in one line.

You can migrate one client at a time: both packages run side by side.

## Mapping

| package:grpc | lucia_grpc |
|---|---|
| `protoc --dart_out=grpc:lib/src/generated` | `protoc --dart_out=lib/src/generated` (messages only) |
| generated `GreeterClient extends Client` | your `GreeterClient`: one `Method.proto(path, Reply.fromBuffer)` + one line per RPC |
| `ClientChannel(host, port:, options: ChannelOptions(credentials: ...))` | `Http2Channel(host, port:, security: ChannelSecurity.tls(...))` (`.insecure()` for h2c) |
| `GrpcWebClientChannel.xhr(uri)` | `GrpcWebChannel(uri)` (`fetch`, streamed) |
| `GrpcOrGrpcWebClientChannel.toSeparateEndpoints(...)` | `platformChannel(host, webUrl: ...)` |
| `ResponseFuture<R>` / `ResponseStream<R>` | `Future<R>` / `Stream<R>`; `channel.callSingle` / `call` for headers, trailers, `cancel()` |
| `CallOptions(metadata:, timeout:)` | `CallOptions(metadata:, timeout:, cancel:, retry:, compression:, ...)` |
| `call.cancel()` | `GrpcCall.cancel()`, a `CancelToken`, cancelling the subscription, or the store task ending |
| `GrpcError`, `StatusCode.notFound` | `GrpcError`, `StatusCode.notFound` (same numbers) |
| `ClientInterceptor.interceptUnary` | `GrpcInterceptor.metadata((path) => {...})`, or `onCall` / `onError` / `onDone` |
| `ChannelOptions(codecRegistry: CodecRegistry(codecs: [GzipCodec()]))` | `GzipCodec` is on by default in `Http2Channel` |
| `channel.onConnectionStateChanged` | `channel.state`, a Lucia store (`Watch` it) |
| Riverpod `FutureProvider` around a call | `GrpcCell(() => request, client.method)` |
| Riverpod `StreamProvider` around a server stream | `GrpcStreamCell(() => request, client.method)` |

## 1. Dependencies and code generation

Remove `grpc` from `pubspec.yaml`, add `lucia` and `lucia_grpc`, and keep
`protobuf` (your generated messages use it). Generate the messages without
the gRPC plugin output:

```sh
protoc --dart_out=lib/src/generated -Iprotos protos/helloworld.proto
```

## 2. The client class

Before, the generator wrote it:

```dart grpc
final channel = ClientChannel(
  'api.example.com',
  options: const ChannelOptions(credentials: ChannelCredentials.secure()),
);
final greeter = GreeterClient(channel);
final reply = await greeter.sayHello(HelloRequest()..name = 'Ada');
```

After, you write one `Method` and one line per RPC. The call site does not
change:

```dart
import 'package:lucia_grpc/io.dart';

import 'src/generated/helloworld.pb.dart';

class GreeterClient {
  GreeterClient(this.channel);
  final GrpcChannel channel;

  static final _sayHello = Method<HelloRequest, HelloReply>.proto(
    '/helloworld.Greeter/SayHello',
    HelloReply.fromBuffer,
  );
  static final _sayHellos = Method<HelloRequest, HelloReply>.proto(
    '/helloworld.Greeter/SayHellos',
    HelloReply.fromBuffer,
  );

  Future<HelloReply> sayHello(HelloRequest request, {CallOptions? options}) =>
      channel.unary(_sayHello, request, options: options);

  Stream<HelloReply> sayHellos(HelloRequest request, {CallOptions? options}) =>
      channel.serverStream(_sayHellos, request, options: options);
}

Future<void> main() async {
  final channel = Http2Channel('api.example.com');
  final reply = await GreeterClient(
    channel,
  ).sayHello(HelloRequest()..name = 'Ada');
  print(reply.message);
  await channel.shutdown();
}
```

## 3. Options, metadata, deadlines and cancellation

`CallOptions` takes the same `metadata` and `timeout`, plus a `CancelToken`
(the same type as `lucia_net`, so one token can stop HTTP and gRPC calls):

```dart
import 'package:lucia_grpc/lucia_grpc.dart';

import 'src/generated/helloworld.pb.dart';

final _sayHello = Method<HelloRequest, HelloReply>.proto(
  '/helloworld.Greeter/SayHello',
  HelloReply.fromBuffer,
);

Future<void> greet(GrpcChannel channel) async {
  final stop = CancelToken();
  try {
    final reply = await channel.unary(
      _sayHello,
      HelloRequest()..name = 'Ada',
      options: CallOptions(
        metadata: {'authorization': 'Bearer abc'},
        timeout: const Duration(seconds: 2),
        cancel: stop,
      ),
    );
    print(reply.message);
  } on GrpcError catch (e) {
    if (e.code == StatusCode.deadlineExceeded) print('too slow');
  }
}
```

Inside a store task (`restartable`, `debounced`, ...) or a `GrpcCell`, a
call is cancelled (`RST_STREAM`) when the task restarts or the store is
disposed; nothing else is needed.

## 4. Interceptors

A `ClientInterceptor` that adds a token becomes one line:

```dart
import 'package:lucia_grpc/io.dart';

String token = 'abc';

final channel = Http2Channel(
  'api.example.com',
  interceptors: [
    GrpcInterceptor.metadata((path) => {'authorization': 'Bearer $token'}),
  ],
);
```

## 5. In a screen

With package:grpc and Riverpod, a reply that follows a text field needs a
`StateProvider`, a `FutureProvider` that watches it and a `ConsumerWidget`;
leaving the screen does not cancel the call on the wire. With Lucia:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';

import 'src/generated/helloworld.pb.dart';

final _sayHello = Method<HelloRequest, HelloReply>.proto(
  '/helloworld.Greeter/SayHello',
  HelloReply.fromBuffer,
);

class Greeting extends StatefulWidget {
  const Greeting({super.key, required this.channel});
  final GrpcChannel channel;

  @override
  State<Greeting> createState() => _GreetingState();
}

class _GreetingState extends State<Greeting> {
  final name = Cell('Ada');
  late final reply = GrpcCell(
    () => HelloRequest()..name = name.value,
    (HelloRequest r) => widget.channel.unary(_sayHello, r),
  );

  @override
  void dispose() {
    reply.dispose(); // cancels a call still running
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(onChanged: (text) => name.value = text),
      Watch(
        (context) => switch (reply.state) {
          AsyncData(:final value) => Text(value.message),
          AsyncError(:final error) => Text('$error'),
          _ => const CircularProgressIndicator(),
        },
      ),
    ],
  );
}
```

Each change of the name cancels the call in flight and starts a new one.
For a server stream, `GrpcStreamCell` works the same way and holds the
newest message.

## 6. In the browser

`GrpcWebChannel` (or `platformChannel`, which picks it on the web) replaces
`GrpcWebClientChannel`. It uses `fetch` and reads the response as it
arrives, so server streams stream (package:grpc's XHR client also
streams). Browsers cannot send a request body while reading the response:
client-streaming calls send all their requests at once when the request
stream ends, and bidi calls cannot interleave. This is the same in every
gRPC-Web client.

## What lucia_grpc does not do

- It is a client only: keep package:grpc (or another server) on the server.
- No stub generator: the client class is written by hand, one line per RPC.
- No server reflection, health service, channelz, xDS or load-balancing
  policies; addresses are tried in order.
- No proxies (`HTTP CONNECT`) or Unix sockets yet.

---

**Where next:** [lucia_grpc](../packages/lucia_grpc/README.md) · [Start](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
