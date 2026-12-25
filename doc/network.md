<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Network: lucia_net</h1>

<p align="center"><b>Typed JSON, retries, caching and cancel, on Lucia's own HTTP client.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Guide-2F6868?style=flat" alt="Guide"> <img src="https://img.shields.io/badge/read-8%20min-1C3C3C" alt="8 min read"></p>

---

**Contents**

- [Calls](#calls)
- [In a store](#in-a-store)
- [Errors](#errors)
- [Auth, retry, cache, timeouts](#auth-retry-cache-timeouts)
- [WebSocket safety](#websocket-safety)
- [Files and progress](#files-and-progress)
- [Another HTTP client](#another-http-client)
- [Testing](#testing)

`lucia_net` is Lucia's optional HTTP client. It handles:

- typed JSON;
- retry;
- timeouts;
- interceptors (auth with token refresh);
- an HTTP cache that also serves when offline;
- upload and download progress;
- multipart files;
- cancellation tied to store tasks.

Every call goes to the log, and server errors go to crash reporting.

All of it runs on a **transport** that you can swap:

| Transport | Package | Platforms |
|---|---|---|
| `HttpTransport` (default) | `lucia_net`: Lucia's own HTTP transport on `dart:io` and the browser's `fetch` | Android, iOS, desktop, server, web |
| your own | implement `Transport` (one method) | any |

Changing the transport changes no other code.

`lucia_net` depends on nothing but `lucia` and the Dart SDK. `HttpTransport`
is Lucia's own HTTP transport:

- on Android, iOS, desktop and server it runs on `dart:io`'s `HttpClient`:
  request bodies stream to the socket, responses stream back, redirects are
  followed (GET and HEAD, and POST after a 303), gzip is decoded, and a
  cancel or timeout closes the socket;
- on the web it runs on the browser's `fetch` (streamed responses,
  `AbortController` to cancel), and on `XMLHttpRequest` when a call has
  `onSend`, so upload progress counts the bytes that really went out.

`HttpTransport(connectTimeout: ...)` limits connecting (not on web), and
`withCredentials: true` sends cookies on cross-origin web calls. On mobile,
desktop and server, `httpTransportWith(HttpClient(...))` from
`package:lucia_net/io.dart` runs it on an `HttpClient` you configured (proxy,
certificates, user agent).

A redirect from `https` to plain `http` is refused: the call fails with
`NetOffline` and nothing is sent in the clear. If a server you trust really
does that, opt in with `Net(allowHttpsToHttpRedirect: true)` (or
`HttpTransport(allowHttpsToHttpRedirect: true)` when you pass your own
transport). On the web the browser decides.

Typed calls decode JSON with Lucia's own one-pass decoder on mobile, desktop
and server (same values as `jsonDecode`, fewer allocations: a key repeated in
every object is one string). A large JSON array that arrives at once is
decoded on several cores; your `fromJson` still runs on the calling isolate.
On the web the browser's `JSON.parse` does it.

```yaml
dependencies:
  lucia_net: ^0.8.0
```

Every code block on this page is a complete Dart file, checked by the test
suite on every run.

## Calls

```dart
import 'package:lucia_net/lucia_net.dart';

class User {
  User(this.id, this.name);
  factory User.fromJson(Map<String, dynamic> json) =>
      User(json['id'] as int, json['name'] as String);
  final int id;
  final String name;
}

final net = Net(baseUrl: 'https://api.shop.dev/v1');

Future<void> examples() async {
  final me = await net.get('/me', as: User.fromJson);
  final users = await net.getList(
    '/users',
    query: {'page': 2},
    item: User.fromJson,
  );
  final created = await net.post(
    '/users',
    json: {'name': 'Ana'},
    as: User.fromJson,
  );
  await net.delete<void>('/users/${created.id}');
  print('${me.name}, ${users.length} users');
}
```

## In a store

Inside a store task (`restartable`, `debounced`, `droppable`, ...), a
request is **cancelled** when the task restarts or the store is disposed.
Nothing more is needed for "latest search wins".

```dart
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

class SearchStore extends AsyncStore<List<String>> {
  SearchStore(this.net) {
    set(const AsyncData([]));
  }

  final Net net;

  void type(String query) => debounced(
    type,
    const Duration(milliseconds: 300),
    () => load(
      () async => [
        for (final hit in await net.get<List<dynamic>>(
          '/search',
          query: {'q': query},
        ))
          hit as String,
      ],
    ),
  );
}
```

## Errors

A failed call throws a `NetError`. Switch on its type:

| Error | When | Retried (GET, HEAD, PUT, DELETE) | Logged as | Crash report |
|---|---|---|---|---|
| `NetOffline` | server unreachable | yes | warn | no |
| `NetTimeout` | call took longer than `timeout` | yes | warn | no |
| `NetCancelled` | `CancelToken`, task restart, store disposed | no | debug | no |
| `NetHttpError` 4xx | bad request, 401, 404, ... | 429 only | warn | no |
| `NetHttpError` 5xx | server failed | 502, 503, 504 | error | yes |
| `NetDecodeError` | response not in the expected shape | no | error | yes |
| `NetTooLarge` | body past `maxResponseBytes` | no | error | yes |

```dart
import 'package:lucia_net/lucia_net.dart';

Future<String> loadName(Net net) async {
  try {
    final json = await net.get<Map<String, dynamic>>('/me');
    return json['name'] as String;
  } on NetHttpError catch (e) {
    if (e.status == 404) return 'nobody';
    rethrow;
  } on NetOffline {
    return 'offline';
  }
}
```

## Auth, retry, cache, timeouts

- **Timeouts.** `timeout` (default 30 s) limits one attempt, body included.
  `deadline` (default 60 s, never less than the timeout) limits the whole
  call, retries and their waits included: a retry starts only if its wait
  ends before the deadline, and its timeout is cut to the time left. So a
  dead server fails a GET within 60 s, not after three full timeouts.
  A `stream` body is held to the same timeout until its last byte, so a
  server that stops sending mid-body fails it with `NetTimeout`.
- **Response size.** `maxResponseBytes` (default 32 MiB,
  `Net.defaultMaxResponseBytes`; null for no limit) is the largest body a
  call reads, counted after gzip is undone, so a small compressed body
  that inflates fails too. A `content-length` above it fails before any
  body is read; a body that runs past it fails as soon as it does. Either
  way the call throws `NetTooLarge` and the connection is closed. It
  covers typed calls, `send` and error bodies. `stream` bodies are for big
  downloads and are not held to it; give `NetRequest(maxResponseBytes:)`
  to limit one, and to raise or lower the limit for any single call.
- **Shared calls in flight.** `Net(shareInFlight: true)` (off by default)
  lets identical GET and HEAD calls that overlap share one network call:
  five widgets asking for `/me` at once send one request. Identical means
  the same method, URL with query, headers, `timeout`, `maxAge` and
  `maxResponseBytes`, with no body, no progress callback and no `extra`.
  Turn it on or off for one call with `get(..., shareInFlight: true)`,
  `getList(..., shareInFlight: true)` or `NetRequest(shareInFlight:)`.
  Each caller gets its own `NetResponse` with its own copy of the bytes,
  and typed calls decode it each for themselves, so no two callers share a
  map or list. A caller waiting on another's call runs no interceptors of
  its own and keeps its own cancel token and store task: cancelling it
  fails only that caller, and if the call it waits on is cancelled it
  sends its own. An error (HTTP status, offline, timeout) reaches every
  caller. With sharing on, a typed call reads its body whole before
  decoding; off, it costs nothing.
- **Retry.** `retry` is the same `RetryPolicy` as `load`'s: how often, the
  first wait (doubling, or the server's `Retry-After`), and in `when`
  which failures. Without `when`, `Net.defaultRetryWhen` decides: it
  retries idempotent methods (GET, HEAD, PUT, DELETE, OPTIONS) after a lost
  connection, a timeout, or HTTP 429 / 502 / 503 / 504. A `when` of your
  own replaces that rule, the method check included, so POST and PATCH are
  retried only if your `when` accepts them (`error.method` is the
  request's). A cancel during a retry wait ends it at once.
- **Auth.** `AuthInterceptor` adds the header and, on a 401, runs one
  shared refresh for every call failing together. It remembers the token
  each call went out with: a 401 for a token that a finished refresh has
  already replaced is re-sent with the new token, without another refresh.
- **Interceptors.** `onError` may return a request to send once more. If
  that one fails too, every interceptor's `onError` still sees the final
  error (with `request.resent` true), so logs and metrics miss nothing.

```dart
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

class Session {
  String? token;
  Future<bool> refresh() async {
    token = 'new-token'; // call your refresh endpoint here
    return true;
  }
}

Net makeNet(Session session) => Net(
  baseUrl: 'https://api.shop.dev/v1',
  headers: {'x-app-version': '1.4.0'},
  timeout: const Duration(seconds: 20),
  retry: RetryPolicy(
    times: 3,
    delay: const Duration(milliseconds: 500),
    // Also retry HTTP 500, for GET only.
    when: (error) =>
        Net.defaultRetryWhen(error) ||
        (error is NetHttpError &&
            error.status == 500 &&
            error.method == 'GET'),
  ),
  deadline: const Duration(seconds: 45),
  cache: MemoryNetCache(maxEntries: 200),
  interceptors: [
    // Adds "authorization: Bearer <token>"; on a 401 it refreshes once
    // (shared by calls failing together) and retries.
    AuthInterceptor(token: () => session.token, refresh: session.refresh),
  ],
);
```

With a cache:

- a GET answers from the cache while the answer is younger than `maxAge`
  (or the server's `Cache-Control: max-age`);
- after that, it asks again with `If-None-Match` / `If-Modified-Since`;
- when the server cannot be reached, it uses the old answer, marked
  `stale`.

Implement `NetCache` to keep answers on disk.

## WebSocket safety

- Use `wss://` (an `https` base URL) whenever the headers carry
  credentials: on `ws://` the bearer token or cookies cross the network in
  clear text. A `ws://` socket to a host other than this machine that
  sends an `authorization` or `cookie` header logs a warning; `localhost`
  and `127.x` stay quiet for local development.
- Reconnect waits double up to `maxDelay`, then are spread by
  ±`reconnectJitter` (default 50%) so a server restart is not met by every
  client at once. The attempt count starts over only once a connection has
  stayed up for `stableAfter` (default 5 s): a server that accepts and
  drops straight away still runs out the policy's attempts.
- A connect that answers after its timeout is closed (code 1001) at once,
  so no authenticated connection is left open unused.
- `dart:io` WebSockets have no limit on the size of one incoming message:
  the server can send a frame of any size and it is held in memory whole.
  Connect only to servers you trust with that.

## Files and progress

```dart
import 'dart:io';

import 'package:lucia_net/io.dart';
import 'package:lucia_net/lucia_net.dart';

Future<void> files(Net net, Directory downloads) async {
  await net.post<void>(
    '/photos',
    form: {'title': 'Cat'},
    files: [fileFromPath('photo', '/path/to/cat.jpg', contentType: 'image/jpeg')],
    onSend: (sent, total) => print('up $sent / $total'),
  );
  await downloadTo(
    net,
    '/reports/2026.pdf',
    File('${downloads.path}/2026.pdf'),
    onReceive: (got, total) => print('down $got / $total'),
  );
}
```

`downloadTo` writes to disk as the data arrives. A failed or cancelled
download leaves no partial file. It uses `net.stream()`, which runs the
interceptors (a 401 refreshes the token) and the retry rules until the
headers arrive; once body bytes flow, a failure ends the stream.

A call read whole (`get`, `send`, ...) is read into one buffer of the
`content-length` size, so a 5 MB answer takes 5 MB of memory.

## Another HTTP client

Lucia has no third-party dependencies, so it ships no adapter for other
HTTP clients. To keep a client you already use (for its proxy settings,
certificate pinning or interceptors), implement `Transport`: one method
that sends a request and returns the response. Everything else (retry,
cancellation, progress, logging, error mapping) stays in `Net`.

## Testing

`FakeTransport` answers fixed responses and records every request.

```dart
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sends the name and reads the answer', () async {
    final fake = FakeTransport()
      ..on('POST', '/users', (r) => FakeResponse.json({'id': 1, ...?(r.json as Map?)}));
    final net = Net(baseUrl: 'https://api.test', transport: fake);
    final user = await net.post<Map<String, dynamic>>('/users', json: {'name': 'Ana'});
    expect(user, {'id': 1, 'name': 'Ana'});
    expect(fake.requests.single.json, {'name': 'Ana'});
  });
}
```

---

**Where next:** [Log, analytics, crash reporting](services.md) · [Start](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
