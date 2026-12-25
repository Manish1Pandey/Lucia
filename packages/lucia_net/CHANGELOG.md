<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_net-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_net-light.png" alt="Lucia" width="160">
  </picture>
</p>

## 0.8.2

- Formatting only: `lib/` now matches `dart format` (pub.dev static analysis).

## 0.8.1

- `NetSocket`: calling `close()` (or disposing the owning store) from a
  state listener when the socket turns `open` no longer raises an uncaught
  `StateError` (`Stream has already been listened to`).

- A long-lived `CancelToken` shared by many calls no longer keeps every
  finished call (and its request body) in memory until it is cancelled.
- An upper-case charset parameter in `Content-Type` (`CHARSET=ISO-8859-1`)
  is now used to decode `NetResponse.text`, `json` and typed calls.

- `NetSocket`: calling `close()` from a state listener when the socket
  turns `reconnecting` no longer leaves a retry timer pending.

- Typed calls (`get<T>`/`post<T>` without cache) no longer hang until the
  timeout when the body is longer than its `content-length`: the whole
  body is decoded, as `send()` already did.
- A quoted charset in `Content-Type` (`charset="iso-8859-1"`) is now used
  to decode `NetResponse.text`, `json` and typed calls, instead of UTF-8.
- `Net.close()` now also fails a call waiting on its cache read or on an
  async `onError` interceptor with `NetCancelled`, instead of answering it
  from stale cache or reporting the closed transport's `NetOffline`.
- `Net.close()` now also fails a `shareInFlight` call that was waiting on
  an identical one with `NetCancelled`, instead of sending it again.
- `Net.stream`: a request whose body cannot be encoded (or a transport
  whose `send` throws synchronously) no longer leaves its timeout timer
  pending.
- `Net.close()` now also stops calls waiting between retries or inside an
  async `onRequest` interceptor: they fail with `NetCancelled` and send
  nothing more, as documented.
- README: the "Part of Lucia" table lists `lucia_prime`, the one-dependency option.
- `NetSocket`: messages queued while offline now go out before a message
  sent from a state listener when the socket opens, as documented.
- Under `HttpOverrides`, the default `dart:io` transport now follows
  redirects with the same rules as without them: an `https` to `http`
  redirect is refused unless `allowHttpsToHttpRedirect` is set, only the
  safe header allow-list goes to another origin, and a caller's
  `content-length` / `transfer-encoding` header is ignored. The same rules
  now apply to `httpTransportWith`, which gains an optional
  `allowHttpsToHttpRedirect` (its `HttpClient` used to follow an `https`
  to `http` redirect and send every header to the new origin).
- `NetSocket.send` with `queueLimit: 0` (or less) no longer throws a
  `RangeError` while not open; the message is dropped, as documented.
- `FakeTransport` cancels its `delay` timer when a request is cancelled or
  times out, so widget tests no longer fail with "A Timer is still pending".
- A huge `cache-control: max-age` no longer makes later GETs to that URL
  throw a `FormatException`; values past 2^31 seconds are capped.
- The cache no longer stores or serves `206 Partial Content`, and requests
  with a `range` header skip the cache.
- The offline stale fallback now finds answers cached under a URL that an
  interceptor rewrote.
- `Net.deadline` now counts from the start of the call, so the first attempt
  is included, as documented.
- Multipart uploads can be sent again (retry, `AuthInterceptor` re-send):
  files from bytes and `fileFromPath` reopen on each send. New
  `FormFile.open` takes a function that returns a fresh stream;
  `FormFile.stream` stays one-shot.

## 0.8.0

First public release. Versions 0.5 to 0.7 were internal; their features are
listed below.

- `Net` client: typed JSON, base URL and default headers, timeouts, retry,
  auth interceptor with token refresh, interceptors, an HTTP cache that also
  serves when offline, upload and download progress, multipart files.
- `getList` turns a JSON array into models one element at a time as it
  arrives (less memory, faster). If the body is broken further on, `item`
  has already run for the elements before the break; the call still fails
  with the decoding error.
- Cancellation tied to store tasks: a restarted or disposed task aborts the
  real connection.
- Safety limits: `maxResponseBytes` (32 MiB by default, per call with
  `NetRequest.maxResponseBytes`) fails a body past it with `NetTooLarge`,
  counted after gzip; `NetSocket` closes a connect that answers after its
  timeout, spreads reconnect waits (`reconnectJitter`), starts the attempt
  count over only after `stableAfter`, and warns on credentials over
  `ws://` to another host; multipart boundaries come from `Random.secure`;
  `HttpOverrides` are checked on every request.
- Typed calls decode JSON with Lucia's own one-pass decoder on the VM
  (same values as `jsonDecode`; repeated keys and short strings are one
  string each); a large JSON array that arrives at once is decoded on
  several cores (helper isolates, results handed back without a copy).
  The web keeps the browser's `JSON.parse`.
- `Net(shareInFlight:)`, `NetRequest.shareInFlight` and the
  `shareInFlight` argument of `get` / `getList`: identical concurrent GET
  and HEAD calls can share one network call (off by default).
- `Net(allowHttpsToHttpRedirect:)` and
  `HttpTransport(allowHttpsToHttpRedirect:)`: an `https` to `http`
  redirect is refused unless you opt in.
- A cancel or timeout closes the socket at once (the server sees it
  close); the connection's bookkeeping runs after the caller has its error.
- Swappable `Transport` (one method). The default `HttpTransport` is
  Lucia's own client with no package dependencies: its own HTTP/1.1 client
  on `dart:io` sockets on mobile, desktop and server (keep-alive pool,
  TLS, chunked bodies, gzip, redirects; body chunks passed on without
  copies; `HttpClient` when `HttpOverrides` are set), the browser's
  `fetch` on the web.
  Upload progress on the web follows `XMLHttpRequest.upload`;
  `httpTransportWith` (in `io.dart`) runs on your own `HttpClient`;
  `withCredentials` for cross-origin cookies on the web.
- Retry: the core `RetryPolicy`, its `when` deciding which failures are
  retried (`Net.defaultRetryWhen` when null: idempotent methods; offline,
  timeout, 429/502/503/504), a cancel ends a retry wait at once,
  and an overall `deadline` (default 60 s) caps a call with its retries.
- `AuthInterceptor` re-sends a 401 for an already replaced token without a
  second refresh; after a re-send fails, every `onError` still sees it
  (`NetRequest.resent`).
- `Net.stream()` runs interceptors and retries until the headers arrive.
- Whole bodies are read into one buffer sized from `content-length`.
- Typed calls (`get(as:)`, `getList`, `post(as:)`, ...) decode JSON while the
  body arrives, without keeping the bytes, when no cache or response
  interceptor needs them.
- A cancel reaches the socket in the same turn (no microtask hop).
- Opt-in native socket engine for plain `http://` on macOS, iOS,
  Android and Linux (`HttpTransport.useNativeSockets = true`; `dart:ffi`
  to the system C library, no native code shipped): less CPU per
  request, and a cancel or timeout shuts the socket down on the calling
  thread. Off by default because large downloads are slower than on
  `dart:io`. HTTPS stays on `dart:io` TLS; Windows and the web keep their
  engines. Where the native engine cannot be used (a link-local IPv6 or
  Unix address), the connection uses `dart:io` by itself.
- `net.socket(path)` → `NetSocket`: a WebSocket (`dart:io` on mobile,
  desktop and server; the browser's `WebSocket` on the web) that reconnects
  with backoff (`RetryPolicy`, capped by `maxDelay`), queues messages sent
  while not connected, decodes typed JSON messages (`json`, `typed`), shows
  its `state` as a Lucia store, sends the client's headers and
  interceptors' headers on every connect, and closes when its store task
  restarts or its store is disposed (or `own()` it).
- Requests logged through `Lucia.logger`, failures sent to `Lucia.crashes`.
- `FakeTransport` and `FakeResponse` in `package:lucia_net/testing.dart`.
