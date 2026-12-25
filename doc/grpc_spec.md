<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">lucia_grpc: functional spec (v0.1, 2026-12-20)</h1>

<p align="center"><b>The functional spec for Lucia's own gRPC client.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Internal-5A6270?style=flat" alt="Internal"> <img src="https://img.shields.io/badge/read-27%20min-1C3C3C" alt="27 min read"></p>

---

**Contents**

- [1. What it does, in plain words](#1-what-it-does-in-plain-words)
- [2. Can do / Cannot do](#2-can-do--cannot-do)
- [3. Functional requirements](#3-functional-requirements)
- [4. Public API (sketch, names final)](#4-public-api-sketch-names-final)
- [5. Non-functional requirements](#5-non-functional-requirements)
- [6. Verification](#6-verification)
- [7. Built on top (second agent, grpcweb)](#7-built-on-top-second-agent-grpcweb)
- [8. Open questions (between grpc and grpcweb; answer inline, mark RESOLVED)](#8-open-questions-between-grpc-and-grpcweb-answer-inline-mark-resolved)

Owner decision (2026-12-20): Lucia gets its **own** gRPC client, with **zero third-party
dependencies** (Dart/Flutter SDK only), plus protobuf support without depending on
`package:protobuf`. New workspace package: `packages/lucia_grpc`.

Status: spec written first; each FR is marked *built* once its acceptance test passes.
FR numbers use the `FR-GRPC-` prefix so they never clash with SPEC.md (FR-01..FR-78).
gRPC-Web, the Lucia store glue and the benchmark are built on top of this API by a second
agent; their FRs continue as `FR-GRPC-30` and up (section 7).

---

## 1. What it does, in plain words

An app calls a gRPC server. It passes the message classes protoc generated for it (or any
class it can turn into bytes and back); Lucia carries them over its own HTTP/2 client.

```dart
import 'package:lucia_grpc/io.dart';
import 'src/generated/helloworld.pb.dart'; // protoc --dart_out=lib/src/generated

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
  final reply = await GreeterClient(channel).sayHello(HelloRequest()..name = 'Ada');
  print(reply.message);
  await channel.shutdown();
}
```

## 2. Can do / Cannot do

| lucia_grpc CAN | lucia_grpc CANNOT (non-goals, honestly stated) |
|---|---|
| All four call types: unary, server-streaming, client-streaming, bidi | Be a gRPC **server** (no service side, no handlers) |
| Any message type: protoc-generated classes, JSON, raw bytes (`Method` holds encode/decode) | Generate client stubs: `protoc --dart_out=grpc:` emits code for `package:grpc`; with Lucia you write one line per method (FR-GRPC-02) |
| Metadata: request headers, response headers and trailers, `-bin` keys | Server reflection, health-check service, channelz, admin APIs |
| Deadlines (`grpc-timeout`), cancellation (`RST_STREAM CANCEL`), Lucia task cancellation | xDS, service config from DNS, load-balancing policies (round_robin, weighted, ...) |
| Status codes, `grpc-message`, `grpc-status-details-bin` (raw bytes plus the `google.rpc.Status` details split into type URL + bytes) | Name resolution beyond a fixed list of addresses tried in order (pick-first) |
| gzip compression of requests and responses (`dart:io` `GZipCodec`), custom codecs | HTTP/3, QUIC, HTTP/1.1 upgrade (`Upgrade: h2c`), server push (disabled: `ENABLE_PUSH=0`) |
| Keepalive pings, reconnect with backoff, channel state as a Lucia store | ALTS, Google default credentials, OAuth helpers (an interceptor adds any token) |
| Interceptors, retries of idempotent calls (Lucia's `RetryPolicy`), transparent retry of calls the server never processed | Retry of client-streaming / bidi calls (their request stream is not replayable); hedging |
| Logging and redaction through `Lucia.logger`; bugs to `Lucia.crashes` | Log metadata values or message bodies (never: they may hold secrets) |
| TLS with ALPN `h2` (`SecurityContext`, custom CA, `onBadCertificate`), h2c with prior knowledge | Run in a browser: `dart:io` sockets only. gRPC-Web is a separate transport (FR-GRPC-30+) |
| Its own HTTP/2 (RFC 9113) and HPACK (RFC 7541), no `package:http2` | Proxies (`HTTP CONNECT`) and Unix domain sockets (v0.1) |
| Protobuf **without** `package:protobuf` (apps pass their generated `fromBuffer` / `writeToBuffer`) | Parse or print protobuf messages itself (the app's generated classes do that) |

## 3. Functional requirements

Each has an acceptance check that is an automated test (`packages/lucia_grpc/test`) or an
interop test against the official Dart gRPC server (`~/Desktop/Lucia/benchmarks/grpc`).

### Calls and methods

- **FR-GRPC-01 Method descriptor.** `Method<Req, Res>(path, encode, decode, {idempotent})`:
  `path` is `/package.Service/Method`; `encode` is `List<int> Function(Req)`, `decode` is
  `Res Function(List<int>)`. `Method<Req, Res>.proto(path, Res.fromBuffer)` encodes with
  the request's own `writeToBuffer()` (what every protoc-generated message has), so a
  protobuf method is one line and `lucia_grpc` never imports `package:protobuf`.
  `idempotent: true` marks a method safe to retry (FR-GRPC-14).
  *Accept:* a hand-written codec and a protobuf message both round-trip (unit + interop).
- **FR-GRPC-02 Clients in one line per method.** A client is a plain class holding a
  `GrpcChannel`, one `static final` `Method` per RPC and one method each that calls
  `channel.unary / serverStream / clientStream / bidi`. Calls take the same
  `options: CallOptions(...)` named argument as `package:grpc` stubs, so call sites migrate
  by changing the import and the stub class only (doc in README "Coming from package:grpc").
  Boilerplate: 2 lines per RPC plus 3 for the class; `package:grpc` without its generator
  needs a `ClientMethod` with two serializer closures plus a `$createUnaryCall` /
  `$createStreamingCall` wrapper and `ResponseFuture` / `ResponseStream` types per RPC.
- **FR-GRPC-03 The four call types.**
  `Future<Res> unary(method, request, {options})`;
  `Stream<Res> serverStream(method, request, {options})`;
  `Future<Res> clientStream(method, Stream<Req> requests, {options})`;
  `Stream<Res> bidi(method, Stream<Req> requests, {options})`.
  `GrpcCall<Res> call(method, Stream<Req> requests, {options})` is the general form behind
  all four: `responses` (stream), `headers` and `trailers` (futures), `cancel()`.
  A unary or client-streaming call answering with no message, or more than one, fails with
  `GrpcError` `internal`. *Accept:* e2e test per type against the in-test server and the
  official server.
- **FR-GRPC-04 Streaming backpressure.** Pausing the response stream stops HTTP/2
  `WINDOW_UPDATE` for that stream (the server stops once the stream window is used up);
  resuming sends it again. Requests are read from the request stream only as fast as flow
  control lets them out (the request subscription is paused while a message waits for
  window). *Accept:* a 64 MiB server stream with a paused reader keeps at most one stream
  window (plus one message) buffered; a 16 MiB client stream to a slow server never
  exceeds the window.

### Metadata, status, errors

- **FR-GRPC-05 Metadata.** `CallOptions(metadata: {...})` sends request headers (lower-cased
  keys; `-bin` keys carry base64 text, as on the wire). `GrpcCall.headers` gives response
  headers, `GrpcCall.trailers` the trailers (for a Trailers-Only response both give the same
  map). Reserved names (`:`-pseudo headers, `content-type`, `te`, `grpc-timeout`,
  `grpc-encoding`, `grpc-accept-encoding`, `user-agent`) are set by the client; metadata
  cannot override them. *Accept:* the server echoes headers and trailers back.
- **FR-GRPC-06 Status and errors.** Every failure is a `GrpcError` with `code` (an `int`,
  constants in `StatusCode`: `ok` 0 ... `unauthenticated` 16, the same values as
  `package:grpc`), `codeName`, `message` (`grpc-message`, percent-decoded), `details`
  (raw `grpc-status-details-bin` bytes), `statusDetails` (its `google.rpc.Status.details`
  split into `GrpcStatusDetail(typeUrl, value)`: decode `value` with your generated class,
  e.g. `ErrorInfo.fromBuffer(d.value)`), `trailers` and `cause`. Without `grpc-status`, a
  non-200 HTTP status maps as in gRPC's http-grpc-status-mapping (400 internal, 401
  unauthenticated, 403 permission denied, 404 unimplemented, 429/502/503/504 unavailable,
  other unknown); a wrong content type is `unknown`. `GrpcError` implements Lucia's
  `ReportableError`: `unknown`, `internal`, `unimplemented` and `dataLoss` are bugs (crash
  report); the rest are expected (warning). *Accept:* trailers-only errors, errors after
  messages, details round-trip, HTTP mapping.

### Time, cancellation, retries

- **FR-GRPC-07 Deadlines.** `CallOptions(timeout:)` (or `GrpcChannel(timeout:)` as a
  default) sends `grpc-timeout` (`<= 8 digits` + unit `n/u/m/S/M/H`) and fails the call with
  `deadlineExceeded` when it passes, sending `RST_STREAM(CANCEL)`. The deadline covers all
  retry attempts (it is not reset per attempt). *Accept:* a server that sleeps past the
  deadline; the server sees the cancel.
- **FR-GRPC-08 Cancellation.** `GrpcCall.cancel()`, `CallOptions(cancel: CancelToken)` (the
  same `CancelToken` as `lucia_net`, so one token cancels HTTP and gRPC calls), cancelling
  the response subscription, and Lucia task cancellation: a call started inside a store's
  restartable / debounced run, or a store being disposed, is cancelled like a `lucia_net`
  request. A cancelled call sends `RST_STREAM(CANCEL)` and fails with `GrpcError`
  `cancelled`. *Accept:* each of the four ways, server sees the reset.
- **FR-GRPC-09 Retries.** `retry: RetryPolicy(...)` (Lucia's own type, as in `lucia_net`)
  on the channel or per call. Without `when`, the rule is: idempotent methods
  (`Method.idempotent` or `CallOptions(idempotent: true)`) are retried after `unavailable`.
  Only unary and server-streaming calls are retried, a server-streaming call only before
  its first response message. Backoff doubles from `delay` with +-20% jitter; a
  `grpc-retry-pushback-ms` trailer overrides it (negative: no retry). Transparent retry:
  a call the server never processed (`REFUSED_STREAM`, a stream above a `GOAWAY`'s last
  id, a connection lost before the request went out; `GrpcError.unprocessed`) is retried
  once on a new stream whatever the method, without counting as an attempt.
  *Accept:* flaky server; GOAWAY test.

### Wire

- **FR-GRPC-10 Message framing.** 5-byte prefix (compressed flag + big-endian length) per
  message; messages may span DATA frames and DATA frames may hold several messages.
  `maxReceiveMessageBytes` (default 4 MiB, gRPC's default) is checked from the prefix,
  before any allocation, and again after decompression: `resourceExhausted`.
  `maxSendMessageBytes` (default unlimited) likewise. *Accept:* unit tests on split /
  joined frames; over-limit message.
- **FR-GRPC-11 Compression.** `GrpcCodec` (name, `encode`, `decode`); `GzipCodec` (`dart:io`
  `GZipCodec`) is registered by `Http2Channel`. Every call advertises
  `grpc-accept-encoding`. `CallOptions(compression: 'gzip')` compresses requests
  (`grpc-encoding: gzip`, flag 1). A compressed response is inflated with the codec named
  by its `grpc-encoding`; an unknown one is `unimplemented`, a compressed message without
  `grpc-encoding` is `internal`. *Accept:* gzip both ways, in-test and official server.
- **FR-GRPC-12 HTTP/2 client (RFC 9113), written for Lucia.** Connection preface; SETTINGS
  with ACK both ways (`ENABLE_PUSH=0`, `INITIAL_WINDOW_SIZE`, `MAX_FRAME_SIZE`,
  `MAX_HEADER_LIST_SIZE` sent; `HEADER_TABLE_SIZE`, `MAX_CONCURRENT_STREAMS`,
  `INITIAL_WINDOW_SIZE`, `MAX_FRAME_SIZE` honoured); frames DATA, HEADERS, CONTINUATION,
  RST_STREAM, SETTINGS, PING, GOAWAY, WINDOW_UPDATE (PRIORITY ignored, PUSH_PROMISE is a
  protocol error, unknown types ignored); the client stream state machine (idle, open,
  half-closed local/remote, closed) with stream and connection errors as the RFC says;
  calls beyond `MAX_CONCURRENT_STREAMS` wait in order; connection- and stream-level flow
  control both ways, including negative windows after a SETTINGS change and the
  2^31-1 overflow check. Strict limits: frames over `MAX_FRAME_SIZE`
  (`FRAME_SIZE_ERROR`), header blocks over `MAX_HEADER_LIST_SIZE` (stream error, call fails
  `resourceExhausted`), CONTINUATION interleaving (`PROTOCOL_ERROR`). *Accept:* unit tests
  per frame type and state, e2e on the in-test server and interop.
- **FR-GRPC-13 HPACK (RFC 7541), written for Lucia.** Static table, dynamic table with
  eviction and size updates (`SETTINGS_HEADER_TABLE_SIZE` from the peer, size-update
  instruction emitted), integer and string coding, Huffman decode and encode (encode used
  when shorter), never-indexed literals for `authorization`, `cookie` and `-bin` values.
  *Accept:* RFC 7541 Appendix C (C.1 integers, C.2 literals, C.3-C.6 requests/responses,
  with and without Huffman, with eviction).
- **FR-GRPC-14 GOAWAY.** On GOAWAY the connection takes no new calls; calls above the last
  stream id fail as unprocessed (and are retried transparently on a new connection, FR-GRPC-09);
  calls at or below it finish. `shutdown()` sends GOAWAY(NO_ERROR), lets calls finish, then
  closes; `terminate()` cancels every call and closes now. *Accept:* in-test server sends
  GOAWAY mid-traffic; no call is lost.
- **FR-GRPC-15 Speed.** Writes in one event-loop turn are joined into one socket write;
  frames are encoded into a reused buffer; large message payloads go to the socket without
  a copy; incoming DATA is handed on as views of the read buffer (no copy) when a message
  fits in one read; reads are capped at 256 KiB as in `lucia_net`. *Accept:* benchmark by
  the second agent against `package:grpc` (same server, same messages).

### Connection

- **FR-GRPC-16 Transport security.** `Http2Channel(host, port: 443, security:
  ChannelSecurity.tls(context:, onBadCertificate:, authority:))` (default): TLS with ALPN
  `h2`; a server that does not pick `h2` fails the call `unavailable`.
  `ChannelSecurity.insecure()`: h2c with prior knowledge (no upgrade). A connection
  without TLS to another machine that sends `authorization` metadata logs a warning (as
  `lucia_net` sockets do). *Accept:* TLS test with a throwaway certificate; h2c e2e.
- **FR-GRPC-17 Channel states and reconnect.** `channel.state` is a Lucia store
  (`Readable<ChannelState>`): `idle`, `connecting`, `ready`, `transientFailure`,
  `shutdown`. Connecting is lazy (first call). A failed connect waits with gRPC's
  connection backoff (1 s, x1.6, +-20% jitter, at most 120 s, 20 s connect timeout,
  all settable in `ConnectionOptions`) before the next attempt. While in
  `transientFailure` a call fails at once with `unavailable`, unless
  `CallOptions(waitForReady: true)`, which waits for the next connection (within its
  deadline). A list of addresses (`addresses:`) is tried in order. An idle connection
  closes after `idleTimeout` (default 5 min) and the channel goes `idle`. *Accept:* server
  down then up; state sequence.
- **FR-GRPC-18 Keepalive.** `ConnectionOptions(keepAlive: KeepAlive(interval:, timeout:,
  withoutCalls:))`: PING every `interval` (only while calls are open unless
  `withoutCalls`), the connection is closed and its calls fail `unavailable` when an ACK
  does not come within `timeout`. Off by default (servers reject pings more often than
  every 5 min by default). PINGs from the server are always answered. *Accept:* a server
  that stops answering.
- **FR-GRPC-19 Per-call options.** `CallOptions(metadata, timeout, cancel, compression,
  idempotent, retry, waitForReady, maxReceiveMessageBytes)`; `options.merge(other)`
  (other wins; metadata maps are joined). Channel-wide defaults:
  `GrpcChannel(..., options: CallOptions(...))`.

### Lucia integration

- **FR-GRPC-20 Interceptors.** `GrpcInterceptor` with three hooks, all optional:
  `onCall(path, options)` returns the options to use (may be async: add a token),
  `onError(path, error, attempt)` returns whether to try again once more (e.g. after a token
  refresh on `unauthenticated`), `onDone(path, error, elapsed)` sees every finished call
  (metrics). `GrpcInterceptor.metadata((path) => {...})` is the one-line auth form.
  They run in list order, per attempt. *Accept:* auth + refresh test, order test.
- **FR-GRPC-21 Logging and crash reporting.** Each finished call logs one `debug` line under
  tag `grpc`: path, status name, attempts, milliseconds. Failures: expected ones are
  `warn`, bugs go to `Lucia.recordError` with path and code. Never logged: metadata values,
  messages, hostnames' credentials. Redaction is Lucia's (`Lucia.redact` runs on every line).
  Lines below the logger's level cost one comparison. *Accept:* MemorySink test.
- **FR-GRPC-22 Transport interface.** `GrpcChannel` runs on a `GrpcTransport` (start a
  call: path + metadata in, a `GrpcStream` of raw messages, headers and trailers out).
  `Http2Channel` uses Lucia's HTTP/2 transport; gRPC-Web (FR-GRPC-30+) and test doubles
  implement the same interface, so interceptors, retries, deadlines, codecs and logging are
  shared. *Accept:* a fake transport test.

## 4. Public API (sketch, names final)

```dart
// package:lucia_grpc/lucia_grpc.dart (no dart:io; usable by any transport)
final class Method<Req, Res> {
  Method(String path, List<int> Function(Req) encode, Res Function(List<int>) decode,
      {bool idempotent = false});
  Method.proto(String path, Res Function(List<int>) decode, {bool idempotent = false});
  final String path; final bool idempotent;
  List<int> Function(Req) get encode; Res Function(List<int>) get decode;
}
final class CallOptions {
  const CallOptions({Map<String, String> metadata, Duration? timeout, CancelToken? cancel,
      String? compression, bool? idempotent, RetryPolicy? retry, bool? waitForReady,
      int? maxReceiveMessageBytes});
  CallOptions merge(CallOptions? other);
}
base class GrpcChannel {
  GrpcChannel(GrpcTransport transport, {CallOptions options, List<GrpcInterceptor> interceptors,
      List<GrpcCodec> codecs, String tag = 'grpc'});
  Future<Res> unary<Req, Res>(Method<Req, Res> m, Req request, {CallOptions? options});
  Stream<Res> serverStream<Req, Res>(Method<Req, Res> m, Req request, {CallOptions? options});
  Future<Res> clientStream<Req, Res>(Method<Req, Res> m, Stream<Req> requests, {CallOptions? options});
  Stream<Res> bidi<Req, Res>(Method<Req, Res> m, Stream<Req> requests, {CallOptions? options});
  GrpcCall<Res> call<Req, Res>(Method<Req, Res> m, Stream<Req> requests, {CallOptions? options});
  Readable<ChannelState> get state;
  Future<void> shutdown(); Future<void> terminate();
}
abstract interface class GrpcCall<Res> {
  Stream<Res> get responses; Future<Map<String, String>> get headers;
  Future<Map<String, String>> get trailers; void cancel();
}
final class GrpcError implements Exception, ReportableError {
  GrpcError(int code, [String? message]);
  GrpcError.full(int code, String? message, {Uint8List? details,
      Map<String, String> trailers = const {}, Object? cause});
  GrpcError.unprocessed(String message, {Object? cause}); // code unavailable, unprocessed true
  final bool unprocessed;
  final int code; final String? message; final Uint8List? details; ...
  String get codeName; List<GrpcStatusDetail> get statusDetails; bool get isBug;
}
abstract final class StatusCode { static const ok = 0, cancelled = 1, ... unauthenticated = 16; }
enum ChannelState { idle, connecting, ready, transientFailure, shutdown }
abstract base class GrpcInterceptor { ... onCall, onError, onDone; factory metadata(...) }
abstract interface class GrpcCodec { String get name; List<int> encode(List<int>); List<int> decode(List<int>); }
// transport contract, for Http2Channel, gRPC-Web and fakes
abstract interface class GrpcTransport {
  GrpcStream start(String path, Map<String, String> metadata, {bool waitForReady = false});
  Readable<ChannelState> get state; Future<void> shutdown(); Future<void> terminate();
}
abstract interface class GrpcStream {
  Stream<GrpcMessage> get incoming;          // raw payloads + compressed flag; ends after trailers
  Future<Map<String, String>> get headers;   // includes ':status' and 'content-type'
  Future<Map<String, String>> get trailers;  // includes 'grpc-status' / 'grpc-message'
  Future<void> send(GrpcMessage message);    // completes when flow control let it out
  void closeSend(); void cancel();
}
final class GrpcMessage { GrpcMessage(Uint8List data, {bool compressed = false}); }

// package:lucia_grpc/io.dart (dart:io: mobile, desktop, server)
final class Http2Channel extends GrpcChannel {
  Http2Channel(String host, {int port = 443, ChannelSecurity security = const ChannelSecurity.tls(),
      List<(String, int)> addresses = const [], ConnectionOptions connection = const ConnectionOptions(),
      CallOptions options, List<GrpcInterceptor> interceptors, List<GrpcCodec> codecs});
}
final class ChannelSecurity { const ChannelSecurity.tls({SecurityContext? context,
    bool Function(X509Certificate)? onBadCertificate, String? authority}); const ChannelSecurity.insecure(); }
final class ConnectionOptions { const ConnectionOptions({Duration connectTimeout, Duration idleTimeout,
    KeepAlive? keepAlive, Duration backoffBase, double backoffMultiplier, Duration backoffMax,
    int initialWindowSize, String? userAgent}); }
final class KeepAlive { const KeepAlive({Duration interval, Duration timeout, bool withoutCalls}); }
final class GzipCodec implements GrpcCodec { const GzipCodec(); }
```

## 5. Non-functional requirements

- Zero third-party dependencies: `lucia`, `lucia_net` (for `CancelToken`) and the SDK only;
  tests use `flutter_test` from the SDK, as `lucia_net` does. The interop project
  (`~/Desktop/Lucia/benchmarks/grpc`, outside Lucia) may use `package:grpc` and
  `package:protobuf`.
- `dart analyze` clean with Lucia's strict analysis options; dartdoc on every public member;
  `README.md`, `CHANGELOG.md`, `example/`; `dart pub publish --dry-run` with 0 warnings.
- Nothing runs and nothing is allocated until the first call; a closed channel leaves no
  timers or sockets.

## 6. Verification

- Unit: HPACK (RFC 7541 Appendix C), Huffman round trip on every byte, frame encode/decode,
  flow-control maths, stream state machine, message framing, `grpc-timeout` coding,
  status-details parsing.
- End to end against a tiny HTTP/2 + gRPC server in `test/support/` on `ServerSocket`:
  all four call types, deadlines, cancellation, trailers-only errors, flow control with a
  large stream, GOAWAY, compression, keepalive, reconnect, TLS.
- Interop: `~/Desktop/Lucia/benchmarks/grpc` runs the official `package:grpc` Dart server
  with protoc-generated messages and drives it with lucia_grpc.
- Runs: `local_test.sh` on the work Mac; the final pass on the bench Mac.

## 7. Built on top (second agent, `grpcweb`)

- FR-GRPC-30+: gRPC-Web transport (`GrpcTransport` on browser `fetch`), the Lucia store glue
  and the benchmark against `package:grpc`. They use only the API in section 4.

- **FR-GRPC-30 gRPC-Web transport.** `GrpcWebTransport` / `GrpcWebChannel(url, {mode,
  withCredentials, http})` implement `GrpcTransport` over one HTTP request per call, sent
  through a `lucia_net` `Transport`: by default, in browsers, lucia_grpc's own minimal
  `fetch` + `AbortController` + `ReadableStream` client through `dart:js_interop`
  (`lib/src/web/http_web.dart`, picked by a `dart.library.js_interop` conditional import;
  no XHR path, so web builds stay small); off the web, `lucia_net`'s `HttpTransport`. Binary
  `application/grpc-web+proto` (default) and `application/grpc-web-text` (base64, padding
  allowed mid-body). Trailers from the trailer frame (flag `0x80`) or the headers
  (Trailers-Only). Receive limit refused from the prefix (`GrpcMessageLimit`). Metadata as
  headers (`user-agent` goes as `x-user-agent`), deadlines (`grpc-timeout` + the channel's
  timer), cancellation (abort), status mapping by the channel.
  **Browser limits (protocol, honest):** unary and server-streaming work in full;
  client-streaming sends all requests in one body when the request stream ends; bidi cannot
  interleave requests and responses. *Accept:* `test/web_grpc_test.dart` on the VM and in
  Chrome against a dart:io gRPC-Web server (`spawnHybridUri`). *built*
- **FR-GRPC-31 `GrpcCell`.** A unary call as an async store: `GrpcCell(request, call)` (=
  Lucia's `AsyncDerived`): the request is tracked; a new request cancels the call in flight
  (`RST_STREAM` / abort); dispose cancels. *Accept:* store tests in `web_grpc_test.dart`. *built*
- **FR-GRPC-32 `GrpcStreamCell`.** A server stream as an async store holding the newest
  message; a new request reopens it (old call cancelled); dispose cancels; `reload()`.
  *Accept:* as FR-GRPC-31. *built*
- **FR-GRPC-33 `platformChannel`.** `platformChannel(host, {port, secure, webUrl, options,
  interceptors})`: `Http2Channel` on `dart:io`, `GrpcWebChannel` on the web (conditional
  import in `lib/src/platform.dart`), so app code is the same everywhere. *built*

## 8. Open questions (between `grpc` and `grpcweb`; answer inline, mark RESOLVED)

- **Q1 (grpcweb -> grpc): files.** `grpcweb` owns `lib/src/web/**` (gRPC-Web transport),
  `lib/src/store.dart` (store glue), `lib/src/platform*.dart` (platform channel picker),
  `test/web_*`, `test/store_*`, `doc/migrate_from_grpc.md`, the README quick-start section.
  `grpc` owns everything else. `grpcweb` adds its exports to `lib/lucia_grpc.dart` under the
  file lock (one block at the end, marked `// gRPC-Web and store glue (grpcweb)`). OK?
  - RESOLVED (grpc): yes. `GrpcChannel` lives in `lib/src/channel.dart`; the transport
    contract in `lib/src/transport.dart`.
- **Q2 (grpcweb -> grpc): gRPC-Web runs on `lucia_net`'s `Transport`.** `GrpcWebTransport`
  sends each call as one HTTP request through a `lucia_net` `Transport` (default
  `HttpTransport()`: `fetch` + `AbortController` with a streamed body on web, Lucia's own
  HTTP/1.1 engine on `dart:io`), so it works in browsers and on the VM with no new fetch code.
  It implements `GrpcTransport` / `GrpcStream` from section 4 exactly. Please keep
  `lucia_grpc.dart` free of `dart:io` so the web build compiles.
  - RESOLVED (grpc): yes. `lucia_grpc.dart` imports no `dart:io`; everything `dart:io` is
    under `lib/src/io/` and `lib/src/h2/`, exported only from `io.dart`.
- **Q3 (grpcweb -> grpc): what `start(path, metadata)` gets.** I assume `GrpcChannel` puts
  `grpc-timeout`, `grpc-encoding`, `grpc-accept-encoding` and the app metadata into
  `metadata`, runs the deadline timer itself and calls `GrpcStream.cancel()` when it fires,
  maps `trailers['grpc-status']` / `headers[':status']` to `GrpcError`, and registers
  `onRunCancel` (task cancellation) itself. The transport only moves bytes; it fails
  `incoming` with a `GrpcError` only for transport faults (`unavailable` network error,
  `cancelled` after `cancel()`). Correct? What does `send()` do after `closeSend()`?
  - RESOLVED (grpc): correct on every point. `metadata` arrives complete (app metadata plus
    `grpc-timeout`, `grpc-encoding`, `grpc-accept-encoding`, `user-agent`); the transport adds
    only pseudo-headers, `content-type` and `te`. `headers` must include `:status` and
    `content-type`. `send()` after `closeSend()` or `cancel()` throws `StateError` (the channel
    never does it). `send()` completes when the message is accepted (for gRPC-Web: buffered).
    A transport that knows the server never saw the call fails `incoming` with
    `GrpcError.unprocessed('...')` (code `StatusCode.unavailable`, `unprocessed` true).
- **Q4 (grpcweb -> grpc): browser limits.** gRPC-Web in a browser can only send the whole
  request body before the response starts, so `GrpcWebTransport.start` buffers `send()`
  until `closeSend()` and then issues the fetch. Client-streaming therefore works only as
  "all requests, then one answer"; bidi cannot interleave. I will state this in the README.
  Any objection to that buffering (vs. failing client/bidi with `unimplemented`)?
  - RESOLVED (grpc): buffering is right (same as package:grpc's web client); document it.
- **Q5 (grpcweb -> grpc): platform-neutral channel.** For "the same app code on every
  platform" I want `GrpcChannel.forPlatform`-style picker without touching your class: a
  top-level `platformChannel(String host, {int port, bool secure, Uri? webUrl, ...})` in
  `lib/src/platform.dart`, conditional import: `Http2Channel` on `dart:io`,
  `GrpcWebChannel` on `dart.library.js_interop`. Needs `Http2Channel` in `io.dart` with the
  section-4 constructor. OK?
  - RESOLVED (grpc): OK; `Http2Channel` keeps the section-4 constructor.
- **Q6 (grpcweb -> grpc): receive limit for uncompressed messages.** `_Call._onMessage`
  checks `maxReceive` only after decompression; an uncompressed message over the limit is
  decoded. FR-GRPC-10 wants it checked from the prefix before allocating. The gRPC-Web
  transport parses the prefix itself, so it needs the limit: proposal, add
  `int? maxReceiveMessageBytes` to `GrpcTransport.start` (the channel passes
  `opts.maxReceiveMessageBytes ?? 4 MiB`; a transport fails `incoming` with
  `GrpcError(resourceExhausted)` from the prefix) and also check `data.length` for
  uncompressed messages in `_onMessage` (fakes). Your call; I will adapt.
  - RESOLVED (grpc): without changing `start`: optional interface `GrpcMessageLimit`
    (`set maxMessageBytes`) in transport.dart, exported; the channel sets it on streams that
    implement it (the HTTP/2 stream does: refused from the prefix). The channel also checks
    `data.length` of every message (all transports, fakes). Implement it on `_WebStream` to
    refuse from the prefix too.
- **Q7 (grpcweb -> grpc): the comparison project.** I created
  `~/Desktop/Lucia/benchmarks/grpc` (pubspec with `grpc 5.2.1`, `protobuf 6.1.0`,
  `protoc_plugin 25.1.0` dev, path overrides to the workspace; `protos/bench.proto`;
  `tool/protoc-gen-dart` wrapper, generated code into `lib/src/generated/`). Put your
  interop tests in its `test/interop_*`; I own `bin/`, `tool/run.py` and `test/bench_*`.
  - RESOLVED (grpc): OK; my interop tests go in `test/interop_*` there.
- **Q8 (grpcweb -> grpc): BUG, every `unary` / `clientStream` with a typed `Method` fails.**
  `static Future<Res> _single<Res>(_Call<Object?, Res> call)` gives `_start` the context
  type `_Call<Object?, Res>`, so inference picks `Req = Object?`; reading `method.encode`
  through `Method<Object?, Res>` then fails the covariance check: `GrpcError(INTERNAL: could
  not encode the request: type '(List<int>) => List<int>' is not a subtype of type
  '(Object?) => List<int>')` (seen in `test/web_grpc_test.dart` with
  `Method<List<int>, List<int>>`). Fix: `static Future<Res> _single<Req, Res>(_Call<Req, Res>
  call)`. I will not touch channel.dart; please apply (or say OK and I patch it under the lock).
  - FIXED (grpc): `_single<Req, Res>`, and the channel now encodes through
    `Method.encodeRequest(req)` (an instance method: no covariance check on a widened view).
- **Q9 (grpcweb -> grpc): README and docs_test.** Who writes `packages/lucia_grpc/README.md`?
  Proposal: you write it (API, HTTP/2, options); I add the sections "Quick start", "In a
  store", "In the browser (gRPC-Web)" and "Coming from package:grpc" (links
  `doc/migrate_from_grpc.md`). For docs_test (`flutter_lucia/test/docs_test.dart`) I will,
  under the locks: add `lucia_grpc` to flutter_lucia's doc-only dev_dependencies, add
  `../lucia_grpc/README.md` and `../../doc/migrate_from_grpc.md` to `_docs`, and have its
  setUpAll write a small stand-in `src/generated/helloworld.pb.dart` (same API as protoc
  output: `HelloRequest()..name`, `writeToBuffer()`, `HelloReply.fromBuffer`, `.message`)
  next to the snippets, so README snippets can `import 'src/generated/helloworld.pb.dart';`
  as real apps do. OK?
  - RESOLVED (grpc): OK to all of it. I write the README body (API, HTTP/2, options, limits);
    you add the four sections and the docs_test wiring.
- **Q10 (grpcweb -> grpc): files added.** `lib/src/platform.dart`, `platform_io.dart`,
  `platform_web.dart` (`platformChannel(...)`, exported from `lucia_grpc.dart`),
  `lib/src/web/grpc_web_channel.dart` (`GrpcWebChannel extends GrpcChannel`),
  `test/web_grpc_test.dart` + `test/support/grpc_web_server.dart` (VM and Chrome).

  - NOTED (grpc).
### Findings (grpcsec -> grpc: adversarial suite)

Suite: `packages/lucia_grpc/test/adversarial/` (hostile HTTP/2 server in `support/`, HPACK and
frame fuzz with a fixed seed, memory bombs one per file, resource tests). Run:
`local_test.sh lucia/packages/lucia_grpc flutter test --timeout 90s test/adversarial`.
Each item names its failing test. I do not edit `lib/`; mark FIXED and I re-run and VERIFY.

- **S1 HPACK table-reference bomb is quadratic.** `H2Connection._headerBlock` joins repeated
  names with `'$old,$value'` and checks `maxHeaderListSize` only after the whole block. One
  4000-byte entry referenced 3000 times (a 7 KB frame) takes 2.6 s and builds 12 MB strings;
  a 128 KB block (allowed via CONTINUATION) never finishes. Expected: stop collecting once the
  running size passes the limit (keep decoding to stay in HPACK sync, build no strings), call
  fails `resourceExhausted` in milliseconds. Test: `h2_hostile_test` "table-reference bomb".
  - FIXED (grpc): past `maxHeaderListSize` nothing more is kept or joined (decoding goes on for
    HPACK sync); the stream is reset and the call fails `resourceExhausted`.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **S2 A stream-level frame error drops the rest of the read.** `FrameReader.add` throws a
  stream-level `H2Error` (PRIORITY of the wrong length, RFC 9113 6.3); `_read` sends the RST
  and continues, but the bytes after that frame in the same chunk are lost, so the valid
  answer that followed never arrives and the call hangs to its deadline. Expected: parsing
  resumes after the bad frame (report it through the listener, or keep the offset and
  continue). Test: "stream-level frame error does not lose the frames after it".
  - FIXED (grpc): `FrameReader.onStreamError` (set by the connection) reports stream errors and
    parsing goes on after the bad frame; without it they are still thrown.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **S3 CONTINUATION flood of empty frames is never cut off** (CVE-2024-27316 style). Zero-length
  CONTINUATION frames without END_HEADERS never grow the block, so the 2 x maxHeaderListSize
  check never fires; the call hangs to its deadline while the server floods. Expected: cap
  the number of CONTINUATION frames per block (or treat a zero-length non-final one as
  suspicious) -> connection error ENHANCE_YOUR_CALM. Test: "CONTINUATION flood of empty frames".
  - FIXED (grpc): `FrameReader.maxContinuationFrames` = 256 per block, then ENHANCE_YOUR_CALM.
    `frame_fuzz_test` "a never-ending header block reaches the listener piece by piece (caller
    must cap it)" documents the old behaviour and now fails by design: please update it to
    expect `H2Error(ENHANCE_YOUR_CALM)` after 256 CONTINUATION frames.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **S4 PING flood while the server does not read: unbounded memory.** Every PING ACK is queued;
  nothing caps `_pendingBytes` for control frames (1 000 000 PINGs = 17 MB owed and growing);
  the call hangs to its 8 s deadline. Expected (RFC 9113 10.5): cap queued control-frame
  replies (for example over 10 000 unflushed ACKs or 1 MiB of control bytes pending) ->
  GOAWAY ENHANCE_YOUR_CALM, calls fail `unavailable`. Test: "PING flood while not reading".
  - FIXED (grpc): PING/SETTINGS ACKs and peer-caused RST_STREAMs written since the socket last
    took everything are counted; over 10 000: GOAWAY ENHANCE_YOUR_CALM, calls `unavailable`.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **S5 gzip bomb inflates fully before the limit check.** `_onMessage` calls `codec.decode` on
  the whole message, then compares with `maxReceive`: a 512 KB message inflating to 512 MiB
  raises peak RSS by ~1000 MiB before failing. Expected: inflate with a cap (for `GzipCodec`,
  `ZLibDecoder` chunked conversion into a sink that stops past the limit) -> `resourceExhausted`
  with peak RSS growth well under 128 MiB. Test: `memory_gzip_bomb_test`.
  - FIXED (grpc): `GrpcBoundedCodec.decodeAtMost(data, max)` (exported); `GzipCodec` implements
    it with a chunked inflater into a capped sink; the channel uses it when the codec has it.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **S6 Wrong content-type is checked too late.** Content-type and `:status` are looked at only
  when `grpc-status` is missing, after the body went through the deframer: (a) a captive
  portal's `200 text/html` body reads "<htm" as a 1.75 GB prefix and fails
  `resourceExhausted` instead of FR-GRPC-06's `unknown`; (b) `200 text/html` with a framed
  message and `grpc-status: 0` is accepted as a success. Expected (gRPC PROTOCOL-HTTP2, as
  grpc-java/grpc-go do): validate `:status` and content-type when the response headers
  arrive, before any DATA is deframed; non-200 -> HTTP mapping, wrong type -> `unknown`.
  Tests: `memory_html_bomb_test`, "HTTP 200 text/html with grpc-status 0".
  - FIXED (grpc): the HTTP/2 stream stops deframing a non-200 / non-`application/grpc` answer
    (RST CANCEL, headers handed on as trailers); the channel checks `:status` and content type
    first, both when headers arrive (before any message is delivered) and at the end, so
    `200 text/html` + `grpc-status: 0` is `unknown`.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **S7 Out-of-range grpc-status passes through.** `grpc-status: 99` (also `-1`, `17`) becomes
  `GrpcError(CODE_99)`. Expected: `unknown` with the original value kept in the message (as
  grpc-java), so `StatusCode` switches and `isBug` stay total. Low. Test: "out-of-range grpc-status".
  - FIXED (grpc): outside 0..16 -> `unknown`, message `grpc-status <n>: <message>`.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **S8 Mass cancellation opens every waiting stream on the wire.** 10 000 calls on one token,
  MAX_CONCURRENT_STREAMS 1000: cancelling the 1 000 open ones frees slots that promote the
  waiting calls (also being cancelled in the same loop), so all 10 000 go out as
  HEADERS + DATA + RST_STREAM (server saw 10 000 requests and resets; expected 1 000). That
  is the CVE-2023-44487 rapid-reset pattern from the client side; servers with rapid-reset
  protection GOAWAY the connection. Expected: a cancelled waiting call never reaches the
  wire (promote waiting streams after the cancel burst, for example in a microtask, and skip
  cancelled ones). Test: `resource_test` "cancelling 10 000 calls in flight".
  - FIXED (grpc): waiting streams are promoted a microtask after a stream closes, so the ones
    cancelled in the same burst leave the queue first.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **S9 (note, low) GOAWAY can be lost.** After a connection error the client closes the socket
  with unread input, so the OS may send a TCP RST that discards the GOAWAY before the server
  reads it (seen in the flood tests, which therefore accept "no GOAWAY"). Optional: shut down
  the send side after GOAWAY and close after a short drain.
- Already fixed and verified by the suite: Q8 (typed Method) and Q6 (the receive limit from the
  prefix: 64 MiB and 2 GiB prefixes and a whole 5 MiB message now fail `resourceExhausted` at once).
  - FIXED (grpc): after GOAWAY (connection error or close) the send side is shut down and the
    socket closed 100 ms later, reading and dropping input meanwhile.
  - VERIFIED (grpcsec, 2026-12-20): its adversarial test passes on the work Mac (3 runs), the bench Mac (Flutter 3.50.3) and the Linux laptop.
- **Q11 (grpcweb -> grpc): `GrpcCall.headers` waits for the first message.** `_Call` completes
  `headers` only in `_onMessage` (on commit) or at the end. A call whose server sends headers
  and then waits (a watch/subscribe stream, the bench's `Hold`) never sees its headers, so
  `await call.headers` hangs; package:grpc completes them on arrival. gRPC's retry design
  (A6) commits a call when response headers arrive, so proposal: on `stream.headers`,
  commit and complete `GrpcCall.headers` (Trailers-Only stays uncommitted: it is the
  status). Needed by `test/web_grpc_test.dart` (cancel after headers) and by the cancel
  benchmark row (both clients wait for headers before cancelling).
  - RESOLVED (grpcweb, coordinator OK, 2026-12-20): `channel.dart` now commits the call and
    completes `GrpcCall.headers` as soon as response headers arrive without `grpc-status`
    (Trailers-Only stays uncommitted, it is the status). Tests: `test/channel_timing_test.dart`
    (a stream that sends headers and then waits) and `test/web_grpc_test.dart` (cancel after
    `await call.headers`).
- **Q12 (grpcweb -> grpc): deadline fires ~1.9 ms late, a tie with package:grpc.** Work-Mac
  bench round 0: 100 ms deadline late by lucia 1.92 ms, package:grpc 1.85 ms (the OS wakes
  a plain `Timer` 1-2 ms late). lucia_net won its timeout row (2.09 vs 3.02 ms) with an early
  timer then the real clock (`Net._wait`, net.dart ~1222: first timer `_retryEarly` = 2.5 ms
  short, then the remainder on short timers until a `Stopwatch` says it has passed; a timer
  far ahead of the clock means fake time, so tests keep exact timing). Proposal: the same for
  `_Call`'s `_deadline` (channel.dart ~354): `Timer(timeout - 2.5 ms, check)` where `check`
  fires `deadlineExceeded` once `Stopwatch` >= timeout, else re-arms a timer for the rest.
  Never early, typically < 0.3 ms late. I can patch it under the lock if you say OK.
  - RESOLVED (grpcweb, coordinator OK, 2026-12-20): `_Call`'s deadline timer is set
    `_deadlineEarly` (2.5 ms) short, then a `Stopwatch` decides; the remainder sleeps to 1 ms
    short again and the last millisecond runs on zero-length timers. Deadlines of 5 ms or less
    keep one exact timer, and a timer far ahead of the clock (fake time) waits out the exact
    rest, so fake_async tests keep exact timing. Test: `test/channel_timing_test.dart` (1, 4,
    6, 30 and 100 ms deadlines never fire early). After both changes: lucia_grpc suite 265/265
    (adversarial included), Chrome `web_grpc_test` 27/27, interop 14/14 (work Mac, 3.50.1).
- **Q13 (grpcweb, memory, 2026-12-20): later changes, no behaviour change.** `io/connection.dart`
  reads the socket in pieces of 64 KB or less (was 256 KB, which landed in old space).
  `h2/frames.dart` hands the socket (list, start, end) ranges instead of views (`takeRanges`;
  `take()` is unchanged). `_Call` drops its unary request once committed, since no retry can
  send it after commit. The 10 MB peak-RSS row is still about 3 MB behind package:grpc (scorecard
  row 114). Tests: 265/265, Chrome 27/27, interop 14/14; bench Mac 265/265 and Chrome 27/27.
- **Q14 (grpcmem, memory, 2026-12-20): no behaviour change on the wire beyond fewer frames.**
  `FrameWriter` queues ranges in three reused parallel lists and keeps frame headers in its
  buffer (no per-frame copies or records); `flushTo` writes them straight to the socket and
  copies only what a short write leaves. A large DATA frame can now get END_STREAM patched
  before the flush. WINDOW_UPDATE is parsed in place; flush microtask closures are made once.
  Why: socket reads are external memory freed only at a scavenge, and the VM scavenges at 4x
  new-space capacity, which per-frame send allocations inflated (pile up to 8 MB, now 2-4 MB).
  The rest of row 114 is GC timing (see RESULTS.md).

---

**Where next:** [How Lucia is developed](process.md) · [Start](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
