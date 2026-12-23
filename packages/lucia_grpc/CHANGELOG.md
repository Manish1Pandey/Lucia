<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_grpc-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_grpc-light.png" alt="Lucia" width="160">
  </picture>
</p>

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
