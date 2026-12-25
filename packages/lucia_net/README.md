<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_net-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_net-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">lucia_net</h1>

<p align="center">
  <b>The HTTP client for Lucia.</b><br>
  JSON in and out, with retries, timeouts, caching and cancel tied to your stores.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.2-2F6868" alt="version 0.8.2"> <img src="https://img.shields.io/badge/third--party%20dependencies-0-2F6868" alt="0 third-party dependencies"> <img src="https://img.shields.io/badge/tests-391%20passing-2F6868" alt="391 tests passing"> <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

---

**Contents**

- [About](#about)
- [Install](#install)
- [Quick start](#quick-start)
- [What it does](#what-it-does)
- [Engines](#engines)
- [Part of Lucia](#part-of-lucia)

## About

- **TYPED JSON.** `net.get('/me', as: User.fromJson)` gives you a `User`.
- **RETRIES, TIMEOUTS, CACHE.** Built in, plus an offline cache and token refresh.
- **CANCEL WITH YOUR STORES.** A call made in a store task is cancelled with that task.
- **ITS OWN CLIENT.** No `http`, no `dio`: written for Lucia.

lucia_net is the optional HTTP client for [Lucia](https://pub.dev/packages/lucia):
it fetches and sends JSON with retries, timeouts, caching and cancellation
tied to your stores.

## Install

```sh
dart pub add lucia lucia_net
```

## Quick start

```dart
import 'package:lucia_net/lucia_net.dart';

Future<void> main() async {
  final net = Net(baseUrl: 'https://api.example.com/v1');
  final me = await net.get<Map<String, dynamic>>('/me');
  print('Signed in as ${me['name']}');
  net.close();
}
```

Typed results: pass `as: User.fromJson` to `get` and it returns your class.
The guide is [doc/start.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/start.md) and the network guide is
[doc/network.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/network.md).

## What it does

- typed JSON;
- retry: idempotent calls after network failures and 429 / 502 / 503 / 504,
  or the failures your `RetryPolicy(when: ...)` accepts;
- timeouts, and a cap on response size (`maxResponseBytes`, 32 MiB by
  default, checked after gzip);
- auth interceptor with token refresh;
- an HTTP cache that also serves when offline;
- progress;
- multipart files;
- cancellation tied to store tasks;
- WebSockets that reconnect by themselves, with typed JSON messages and the
  connection state as a store:

```dart
import 'package:lucia_net/lucia_net.dart';

class Price {
  Price(this.symbol, this.value);
  factory Price.fromJson(Map<String, dynamic> json) =>
      Price(json['symbol'] as String, (json['value'] as num).toDouble());
  final String symbol;
  final double value;
}

void main() {
  final net = Net(baseUrl: 'https://api.example.com');
  final live = net.socket('/prices'); // wss://api.example.com/prices
  live.typed(Price.fromJson).listen((p) => print('${p.symbol} ${p.value}'));
  live.sendJson({'subscribe': 'BTC'}); // waits until connected
  // live.state is a store: connecting, open, reconnecting, closed.
  // Read live.state.state inside a Watch to show it.
  live.state.addListener(() => print(live.state.peek));
  // Later: live.dispose(), or own(net.socket(...)) in a store.
}
```

Use `wss://` for sockets that send credentials; a `ws://` socket to
another machine with an `authorization` or `cookie` header logs a warning.
`dart:io` puts no size limit on one incoming WebSocket message, so connect
only to servers you trust with that. Details: the "Response size" and
"WebSocket safety" parts of [doc/network.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/network.md).

It depends on nothing but `lucia` and the Dart SDK. It runs on a swappable
transport: by default Lucia's own HTTP/1.1 client on `dart:io` sockets and
the browser's `fetch`, or your own `Transport`.

On `dart:io` the built-in client follows redirects for GET and HEAD (and
after a 303), at most 5. It refuses a redirect from `https` to `http`, and
when a redirect leaves the origin (scheme, host or port) it keeps only
`accept`, `accept-encoding`, `accept-language`, `cache-control`,
`content-language`, `content-type`, `pragma` and `user-agent`: tokens,
cookies, API keys and any other custom header stay behind. The request's
`content-length` / `transfer-encoding` are always set by the client from
the body; a header of either name you pass is ignored.

## Engines

- Plain `http://` uses `dart:io` sockets by default. On macOS, iOS,
  Android and Linux it can use a native socket instead (non-blocking,
  driven through `dart:ffi` and the system C library, no native code
  shipped): set `HttpTransport.useNativeSockets = true` (read when a
  connection opens). It spends less CPU per request, and a cancel or
  timeout shuts it down on the calling thread; large downloads are
  slower than on `dart:io`, which is why it is off by default. Where it
  cannot be used (a link-local IPv6 or Unix address, or no native
  support), the connection uses `dart:io` by itself.
- `https://` always uses `dart:io` TLS (`SecureSocket`).
- Windows uses `dart:io` sockets; the web uses `fetch`.

[example/main.dart](example/main.dart) runs offline: it answers from a
`FakeTransport`, so `dart run example/main.dart` needs no server.

## Part of Lucia

`lucia_net` is one package of [Lucia](https://github.com/Manish1Pandey/Lucia),
state management for Flutter with its own routing, networking and gRPC,
and no third-party dependencies.

| Package | What |
|---|---|
| [`lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia) | The core, pure Dart. |
| [`flutter_lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/flutter_lucia) | Widgets for Flutter. Includes `lucia`. |
| [`lucia_router`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_router) | Typed routes, deep links, guards. |
| [`lucia_grpc`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_grpc) | gRPC client with its own HTTP/2, and gRPC-Web. |
| [`lucia_paths`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_paths) | Folders to save files in, on each system. |
| [`lucia_test`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_test) | Store test helpers (now in `flutter_lucia`). |
| [`lucia_lint`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_lint) | Editor warnings and quick fixes. |
| [`lucia_prime`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_prime) | All of Lucia in one dependency. |
