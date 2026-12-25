<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_grpc-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_grpc-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">lucia_grpc</h1>

<p align="center">
  <b>The gRPC client for Lucia.</b><br>
  Its own HTTP/2 and HPACK, and gRPC-Web in the browser.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.2-2F6868" alt="version 0.8.2"> <img src="https://img.shields.io/badge/third--party%20dependencies-0-2F6868" alt="0 third-party dependencies"> <img src="https://img.shields.io/badge/tests-269%20passing-2F6868" alt="269 tests passing"> <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

---

**Contents**

- [About](#about)
- [Install](#install)
- [Declare a client](#declare-a-client)
- [Calls](#calls)
- [Options](#options)
- [Errors](#errors)
- [Cancellation tied to stores](#cancellation-tied-to-stores)
- [Calls in stores: GrpcCell and GrpcStreamCell](#calls-in-stores-grpccell-and-grpcstreamcell)
- [In the browser (gRPC-Web)](#in-the-browser-grpc-web)
- [Retries and interceptors](#retries-and-interceptors)
- [Connection](#connection)
- [HTTP/2 and speed](#http2-and-speed)
- [Coming from package:grpc](#coming-from-packagegrpc)
- [What it does not do](#what-it-does-not-do)
- [Part of Lucia](#part-of-lucia)

## About

- **ITS OWN HTTP/2.** HTTP/2 and HPACK written for Lucia on `dart:io` sockets.
- **EVERY CALL TYPE.** Unary, server streaming, client streaming and bidi, with deadlines and retries.
- **IN THE BROWSER TOO.** gRPC-Web on the web, the same client code.
- **NO PACKAGE:GRPC.** Carries your protoc-generated messages without `package:grpc` or `package:protobuf`.

lucia_grpc is the gRPC client for [Lucia](https://pub.dev/packages/lucia). It
has its own HTTP/2 and HPACK, written for Lucia on `dart:io` sockets, and
carries your protoc-generated messages without depending on
`package:protobuf`. Unary, server-streaming, client-streaming and bidi
calls, deadlines, cancellation tied to your stores, retries, interceptors,
gzip, keepalive and reconnect. No third-party dependencies.

## Install

```sh
dart pub add lucia lucia_grpc
```

Generate your messages as usual, without the gRPC plugin output:

```sh
protoc --dart_out=lib/src/generated -Iprotos protos/helloworld.proto
```

## Declare a client

A client is a plain class: one `Method` per RPC (its path, how requests
become bytes and how bytes become responses) and one line per call.
`Method.proto` takes the generated `fromBuffer` and encodes requests with
their own `writeToBuffer()`.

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

  Future<HelloReply> sayHello(HelloRequest request, {CallOptions? options}) =>
      channel.unary(_sayHello, request, options: options);
}

Future<void> main() async {
  final channel = Http2Channel('api.example.com'); // TLS, ALPN h2, port 443
  final reply = await GreeterClient(
    channel,
  ).sayHello(HelloRequest()..name = 'Ada');
  print(reply.message);
  await channel.shutdown();
}
```

Any other format works too: `Method(path, encode, decode)` with your own
functions (JSON, raw bytes, another serializer).

## Calls

| Call | Method | Returns |
|---|---|---|
| unary | `channel.unary(method, request)` | `Future<Res>` |
| server streaming | `channel.serverStream(method, request)` | `Stream<Res>` |
| client streaming | `channel.clientStream(method, requests)` | `Future<Res>` |
| bidi | `channel.bidi(method, requests)` | `Stream<Res>` |
| any, with headers and trailers | `channel.call(method, requests)` / `callSingle(method, request)` | `GrpcCall<Res>` |

`GrpcCall` gives `responses`, `headers`, `trailers` and `cancel()`.
Pausing a response stream stops the server once the stream's HTTP/2 window
(1 MiB by default) is full; requests are read from your stream only as
fast as flow control lets them out.

```dart
import 'package:lucia_grpc/io.dart';

final echo = Method<List<int>, List<int>>(
  '/demo.Echo/Chat',
  (bytes) => bytes,
  (bytes) => bytes,
);

Future<void> chat(GrpcChannel channel, Stream<List<int>> outgoing) async {
  final call = channel.call(
    echo,
    outgoing,
    options: const CallOptions(
      metadata: {'x-room': 'lobby'},
      timeout: Duration(seconds: 30),
    ),
  );
  print('server: ${(await call.headers)['server']}');
  await for (final message in call.responses) {
    print('${message.length} bytes');
  }
  print('status: ${(await call.trailers)['grpc-status']}');
}
```

## Options

`CallOptions` per call, or as channel-wide defaults
(`Http2Channel(..., options: CallOptions(...))`; a call's own options win,
metadata maps are joined):

- `metadata`: request headers; `-bin` keys carry base64 text.
- `timeout`: the deadline, sent as `grpc-timeout`, covering every retry.
- `cancel`: a `CancelToken` (the same type as lucia_net's).
- `compression`: `'gzip'` compresses requests; gzip responses are always
  accepted.
- `idempotent`, `retry`: see below.
- `waitForReady`: wait for a connection instead of failing while the
  channel is in transient failure.
- `maxReceiveMessageBytes` (4 MiB by default) and `maxSendMessageBytes`.

## Errors

Every failure is a `GrpcError`: `code` (`StatusCode.notFound`, ...),
`codeName`, `message`, `trailers`, and `statusDetails`, the
`google.rpc.Status` details as type URL plus bytes, so you decode them
with your generated classes:

```dart
import 'package:lucia_grpc/lucia_grpc.dart';

Future<String?> nameOf(Future<String> Function() lookup) async {
  try {
    return await lookup();
  } on GrpcError catch (e) {
    if (e.code != StatusCode.notFound) rethrow;
    for (final detail in e.statusDetails) {
      print('${detail.typeName}: ${detail.value.length} bytes');
    }
    return null;
  }
}
```

A response that is not gRPC at all (a proxy's `502`, a captive portal's
HTML) maps as gRPC's HTTP mapping says (`503` is `unavailable`, a wrong
content type is `unknown`) without reading its body as messages.

## Cancellation tied to stores

A call started inside a store's restartable or debounced task is cancelled
when the task restarts or the store is disposed, as lucia_net requests are:
the stream is reset (`RST_STREAM CANCEL`), the server sees it, and the call
fails with `cancelled`.

## Calls in stores: `GrpcCell` and `GrpcStreamCell`

`GrpcCell(request, call)` is a unary call as an async store;
`GrpcStreamCell(request, call)` is a server stream as one, holding the
newest message. `request` builds the request from other stores and is
tracked: when the request changes, the call in flight is cancelled on the
wire and a new one starts. Disposing the cell (or the store that `own`s
it) cancels it too. Pass your client's methods as the call.

```dart
import 'package:flutter/material.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';

import 'src/generated/helloworld.pb.dart';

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

// Scope.watch makes the store when the screen opens and disposes it (and
// so cancels both calls) when the screen closes.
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
```

The same screen with package:grpc and Riverpod is 44 lines, with BLoC 62;
this one is 40, client class included (lucia_grpc has no generator to
write it for you; counted in `lucia-grpc-comparison/ergo`). Logging,
redaction and crash reports come from the channel (tag `grpc`).

## In the browser (gRPC-Web)

`GrpcWebChannel(url)` is a `GrpcChannel` that speaks gRPC-Web over the
browser's `fetch` (through `dart:js_interop`, no packages): binary
`application/grpc-web+proto` by default, `mode: GrpcWebMode.text` for
`application/grpc-web-text` (base64). Responses stream as they arrive;
trailers come from the trailer frame. Deadlines, cancellation
(`AbortController`), metadata, status codes, interceptors, retries and the
stores above work as on `dart:io`, so client classes are unchanged. Point
it at a gRPC-Web endpoint (Envoy's `grpc_web` filter, `grpcwebproxy`, or a
server that speaks gRPC-Web).

`platformChannel(host, webUrl: ...)` picks `Http2Channel` on mobile,
desktop and server and `GrpcWebChannel` in browsers, so one line of app
code serves every target:

```dart
import 'package:lucia_grpc/lucia_grpc.dart';

final channel = platformChannel(
  'api.example.com',
  webUrl: Uri.parse('https://web.example.com'),
);
```

What browsers cannot do (true of every gRPC-Web client): send a request
body while reading the response. Unary and server-streaming calls work in
full. Client-streaming calls send all their requests in one body when the
request stream ends; bidi calls do the same, so requests and responses
cannot interleave. Response headers and trailers must be exposed by the
server's CORS policy (`access-control-expose-headers: grpc-status,
grpc-message, ...`).

## Retries and interceptors

`retry: RetryPolicy(...)` is Lucia's own policy type. Without `when`,
idempotent calls (`Method(..., idempotent: true)` or
`CallOptions(idempotent: true)`) are retried after `unavailable`, with
doubling backoff (+-20% jitter); a `grpc-retry-pushback-ms` trailer
overrides the wait. A call the server never processed (refused stream,
GOAWAY) is sent again once, whatever the method. Only unary and
server-streaming calls are retried (a request stream cannot be replayed),
a stream only before its first response.

```dart
import 'package:lucia_grpc/io.dart';

final class Refresh extends GrpcInterceptor {
  Refresh(this.refreshToken);
  final Future<void> Function() refreshToken;

  @override
  Future<bool> onError(String path, GrpcError error, int attempt) async {
    if (error.code != StatusCode.unauthenticated) return false;
    await refreshToken();
    return true; // try once more, with fresh metadata
  }
}

Http2Channel connect(
  Future<String> Function() token,
  Future<void> Function() refresh,
) => Http2Channel(
  'api.example.com',
  interceptors: [
    GrpcInterceptor.metadata(
      (path) async => {'authorization': 'Bearer ${await token()}'},
    ),
    Refresh(refresh),
  ],
);
```

Each finished call logs one `debug` line under tag `grpc` (path, status,
attempts, milliseconds). Expected failures are warnings; `unknown`,
`internal`, `unimplemented` and `dataLoss` go to `Lucia.crashes`. Metadata
values and messages are never logged.

## Connection

`Http2Channel(host, port: 443)` uses TLS with ALPN `h2`
(`ChannelSecurity.tls(context: ..., onBadCertificate: ...)`);
`ChannelSecurity.insecure()` is HTTP/2 without TLS (h2c, prior knowledge)
for local servers:

```dart
import 'package:lucia_grpc/io.dart';

final local = Http2Channel(
  'localhost',
  port: 50051,
  security: const ChannelSecurity.insecure(),
  connection: const ConnectionOptions(
    keepAlive: KeepAlive(interval: Duration(minutes: 5)),
    idleTimeout: Duration(minutes: 5),
  ),
);
```

- Lazy: the first call connects. `channel.state` is a Lucia store
  (`idle`, `connecting`, `ready`, `transientFailure`, `shutdown`).
- A failed connect waits 1 s, then x1.6 each time (+-20%, at most 120 s)
  before the next try; calls meanwhile fail fast with `unavailable` unless
  `waitForReady`. `addresses:` are tried in order.
- GOAWAY: no new calls on that connection; calls it never processed go to
  a new one; running calls finish.
- `shutdown()` lets running calls finish; `terminate()` cancels them.

## HTTP/2 and speed

Lucia's own HTTP/2 (RFC 9113) and HPACK (RFC 7541, tested on the RFC's
Appendix C vectors): stream and connection flow control both ways,
`MAX_CONCURRENT_STREAMS` queueing, CONTINUATION, PING, GOAWAY, strict
limits on frame and header sizes, and caps on floods (CONTINUATION, PING).
Frames of one event-loop turn go out in one socket write, payloads from
8 KiB up go to the socket without a copy, and a message inside one read is
handed to your decoder as a view of the read buffer.

## Coming from package:grpc

Same servers, same protoc messages, same status codes and `CallOptions`
shape. Change the import, generate messages without `grpc:`, swap
`ClientChannel` for `Http2Channel` (or `GrpcWebClientChannel` for
`GrpcWebChannel`) and write the client class (one `Method` and one line
per RPC). Call sites stay the same. Step by step:
[doc/migrate_from_grpc.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/migrate_from_grpc.md).

## What it does not do

- Serve: this is a client. Use a server in any language.
- Generate stubs: protoc's `grpc:` output targets `package:grpc`; here a
  client is a few lines you write (above).
- Server reflection, health checking, channelz, xDS, load-balancing
  policies, name resolution beyond a fixed list of addresses.
- HTTP/3, proxies (`CONNECT`), Unix sockets.
- Retry client-streaming or bidi calls, or hedge.

The full functional spec is
[doc/grpc_spec.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/grpc_spec.md).

## Part of Lucia

`lucia_grpc` is one package of [Lucia](https://github.com/Manish1Pandey/Lucia),
state management for Flutter with its own routing, networking and gRPC,
and no third-party dependencies.

| Package | What |
|---|---|
| [`lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia) | The core, pure Dart. |
| [`flutter_lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/flutter_lucia) | Widgets for Flutter. Includes `lucia`. |
| [`lucia_router`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_router) | Typed routes, deep links, guards. |
| [`lucia_net`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_net) | HTTP client: typed data, retries, cache, cancel. |
| [`lucia_paths`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_paths) | Folders to save files in, on each system. |
| [`lucia_test`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_test) | Store test helpers (now in `flutter_lucia`). |
| [`lucia_lint`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_lint) | Editor warnings and quick fixes. |
| [`lucia_prime`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_prime) | All of Lucia in one dependency. |
