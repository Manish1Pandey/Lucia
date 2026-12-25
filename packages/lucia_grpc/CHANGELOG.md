<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_grpc-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_grpc-light.png" alt="Lucia" width="160">
  </picture>
</p>

## Unreleased

- Fixed: a `timeout` or `cancel` token that a `GrpcInterceptor.onCall` returned was ignored, so the call sent no `grpc-timeout` and could hang forever; both now apply (the timeout counted from the start of the call).
- Fixed: `retry` and `idempotent` returned by `GrpcInterceptor.onCall` were ignored, so the call was not retried; they now decide whether the attempt is retried.
- Fixed: `GrpcChannel.shutdown()` followed by `terminate()` while a call was still in an async interceptor left the `shutdown()` future pending until the interceptor finished (forever if it never did); it now completes.
- Fixed: `GrpcChannel.terminate()` now cancels calls still in an async interceptor or waiting between retries with `cancelled` at once, instead of letting them run on and fail later with `unavailable` ('channel shut down').
- Docs: the functional spec (`doc/grpc_spec.md`) now shows the real `GrpcError` constructors (`GrpcError`, `GrpcError.full`, `GrpcError.unprocessed`); it showed an `unprocessed:` parameter that does not exist.
- Fixed: `GrpcChannel.shutdown()` no longer fails a call that started before it but was still awaiting an async interceptor (such as `GrpcInterceptor.metadata` fetching an auth token) with `unavailable` ('channel shut down'); the call goes out and finishes. Retries after shutdown are still refused.
- Fixed: when a server sent SETTINGS and GOAWAY together on a new connection (a draining server), the waiting call hung until its deadline (forever without one) while the channel reported `ready`; it now counts as a failed connect.
- Fixed: pausing a gRPC-Web response stream before the response arrived gave no backpressure; the whole body was read into memory.
- Fixed: `Http2Channel.terminate()` now ends open calls with `cancelled`, as documented, instead of `unavailable` (which retried idempotent calls).
- Fixed: a call on a `GrpcWebTransport` that was shut down directly fails with `unavailable` instead of `internal`.
- Fixed: `Http2Channel.terminate()` also ends calls queued behind MAX_CONCURRENT_STREAMS with `cancelled`, not `unavailable` ('channel shut down').
- Fixed: `GrpcChannel.shutdown()` lets calls already started finish, as documented, including calls queued behind MAX_CONCURRENT_STREAMS or waiting for the connection; before, they failed at once with `unavailable`.

- README: the "Part of Lucia" table lists `lucia_prime`, the one-dependency option.
- Fixed: cancelling a server stream (`.first`, `break`) while more messages sat in the same DATA frame threw an uncaught `StateError` and broke the HTTP/2 connection for every other call.
- Fixed: two calls with header blocks of 8 KiB or more opened together could send the wrong (corrupted) headers for the first call.
- Fixed: `grpc-message` with a bare `%` (such as `100% done`) no longer turns into control characters.
- Fixed: `ConnectionOptions.connectionWindowSize` below 65535 caused a false FLOW_CONTROL_ERROR; the connection window is now at least 65535.
- Fixed: a long-lived `CancelToken` no longer keeps finished calls in memory.
- Metadata values must be printable ASCII; other characters fail the call with `internal` instead of being cut to their low byte on the wire.
- Metadata keys must be printable ASCII (no space or control character); other keys fail the call with `internal` instead of going out under another header name.
- A `userAgent` with characters outside printable ASCII is sent percent-encoded (UTF-8) instead of as raw or cut bytes.
- Fixed: a gRPC-Web trailer frame is limited to 64 KiB; a larger length prefix fails the call with `resourceExhausted` instead of buffering up to 2 GiB.
- Fixed: a long-lived `CancelToken` shared by many calls no longer grows by a listener per call.
- A server SETTINGS frame with ENABLE_PUSH=1 is now a PROTOCOL_ERROR (RFC 9113 6.5.2).
- The `user-agent` now reports the package version 0.8.1 (it said 0.8.0).
- Fixed: a gRPC-Web call whose `Transport` threw something other than a `NetError` (such as an unsupported URL scheme) never ended and raised an uncaught error; it now fails with `internal`.
- Fixed: a `GrpcTransport` whose `start()` or stream `send()` threw a non-`GrpcError` left the call hanging with an uncaught error; it now fails with `internal`.
- Fixed: `ConnectionOptions.connectTimeout` is one budget for TCP, TLS and the server's SETTINGS; a slow server could hold a connect for up to twice the limit.

## 0.8.1

- Braces on every `if` body in the HTTP/2 connection; no behaviour change.

## 0.8.0

First release.

- `GrpcChannel` with unary, server-streaming, client-streaming and bidi
  calls on any `GrpcTransport`; `Http2Channel` on Lucia's own HTTP/2
  client (`package:lucia_grpc/io.dart`).
- `Method<Req, Res>`: a path plus encode / decode functions;
  `Method.proto` takes protoc-generated messages without a
  `package:protobuf` dependency.
- `CallOptions`: metadata, deadlines (`grpc-timeout`), `CancelToken`,
  compression, retries (Lucia's `RetryPolicy`), `waitForReady`, message
  size limits.
- `GrpcError` with status code, message, trailers and the
  `google.rpc.Status` details.
- Interceptors, transparent retry of unprocessed calls, Lucia task
  cancellation, logging and crash reporting through Lucia's services.
- HTTP/2 (RFC 9113) and HPACK (RFC 7541) written for Lucia: TLS with ALPN
  `h2` or h2c, flow control, GOAWAY, keepalive, reconnect with backoff,
  channel state as a Lucia store, gzip.
- Deadlines are timed on a stopwatch, never ending early on any platform
  (web clocks tick in whole milliseconds); HPACK Huffman coding is exact in
  JS and wasm builds too.
