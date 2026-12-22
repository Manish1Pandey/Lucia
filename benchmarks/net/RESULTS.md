<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# lucia_net compared with dio, http, chopper, retrofit and GetConnect

Measured on 2026-12-19 on this Mac (Apple Silicon), Flutter 3.50.1 stable.

Versions: lucia_net 0.8.0 (path, default `HttpTransport` on package:http), dio 5.11.1,
http 1.7.0, chopper 8.7.1 + chopper_generator 8.7.1, retrofit 4.10.0 +
retrofit_generator 10.3.4, get 4.7.3 (GetConnect). These are the newest versions
pub would resolve together. build_runner is 2.16.2+1, because 2.17.2 conflicts with
the generators.

`lucia_net_dio` is left out on purpose. Lucia now has a zero-third-party rule, so
the dio adapter is being removed from the workspace.

## How it works

- `lib/harness/server.dart` is a `dart:io` `HttpServer` on 127.0.0.1 with a random
  port. Its endpoints:
  - JSON GET and POST
  - a "500, 500, then 200" endpoint and an always-500 endpoint
  - a slow endpoint. It takes over the raw socket, so it can see the client close
    the connection.
  - 401 until the token is refreshed. The refresh takes 100 ms.
  - a 5 MB binary body
  - bad JSON, and 404
- `lib/harness/contract.dart` defines the common API (`ApiClient`), the typed error
  (`ApiError`: `ApiHttpError`, `ApiTimeout`, `ApiCancelled`, `ApiNetwork`,
  `ApiDecode`) and the logging hook.
- `lib/clients/*.dart` holds one implementation per library. Each one does the
  following:
  - typed GET and POST
  - retry of GET on 5xx: 2 retries, with the wait doubling from 20 ms
  - timeout and cancellation
  - Bearer header, plus one shared ("single-flight") refresh on 401
  - `->`, `<-` and `xx` log lines
  - mapping of every failure to `ApiError`
- `test/behaviour_test.dart` runs 11 identical tests against every client.
  `test/lucia_net_findings_test.dart` checks lucia_net's own built-in behaviour.
- The benchmarks take the median of 5 runs after a warm-up run. Each client was
  measured twice, once in each order, and the better median is kept. The server
  runs in its own isolate.
  - **JIT**: `flutter test test/bench_test.dart`, all 6 clients.
  - **AOT**: `dart compile exe bin/bench_aot.dart`, 5 clients. GetConnect is left
    out because package:get imports Flutter, so it cannot be compiled outside the
    Flutter engine.
- Memory: `test/memory_test.dart` runs one client per process and records peak RSS
  growth over five 5 MB downloads. I ran it 3 times per client and report the
  median.
- Line counts come from `tool/count_lines.py`. They count code lines only, with no
  blank, comment, import or `part` lines. Generated files are not counted. dio and
  retrofit both include `dio_shared.dart` (interceptors and error mapping).

Commands to run it again:
```
flutter test test/behaviour_test.dart test/lucia_net_findings_test.dart
flutter test test/bench_test.dart
dart compile exe bin/bench_aot.dart -o /tmp/bench && /tmp/bench
for c in lucia_net http dio chopper retrofit GetConnect; do flutter test test/memory_test.dart --dart-define=CLIENT=$c; done
python3 tool/count_lines.py
```

## 1. Behaviour: same 11 tests on every client

All 6 clients pass all 11 tests (66 of 66). What differs is how much code it took
to get there:

| Test | lucia_net | http | dio | chopper | retrofit | GetConnect |
|---|---|---|---|---|---|---|
| typed GET + log hook | built in (`as:` + Interceptor) | manual | interceptor | interceptor | generated + dio interceptor | modifiers |
| typed POST JSON | built in | manual | built in | built in | generated | built in |
| retry 500, 500, 200 (3 hits) | **own loop**: built-in retry skips 500 | own loop | own interceptor | own interceptor | own dio interceptor | own loop |
| gives up after 3, `ApiHttpError(500)` | yes | yes | yes | yes | yes | yes |
| 404 not retried | yes | yes | yes | yes | yes | yes |
| bad JSON → `ApiDecode` | built in (`NetDecodeError`) | manual | manual mapping | manual | manual mapping | manual (see G2) |
| timeout → `ApiTimeout`, socket closed | built in, covers the whole call | own timer + abort | `receiveTimeout` | own timer + abort (see C1) | `@DioOptions` | per-call client |
| cancel → `ApiCancelled` < 600 ms, server sees close | built in `CancelToken` | `AbortableRequest` | `CancelToken` | `@AbortTrigger` | `@CancelRequest` (see R1) | **workaround**: per-call `GetHttpClient`, force-closed |
| 10 parallel 401s → 1 refresh | built in `AuthInterceptor` | own shared future | own shared future | Authenticator + own shared future | own shared future | authenticator + own shared future |
| unreachable → `ApiNetwork` | built in (`NetOffline`) | manual | mapping | manual | mapping | string match on `statusText` |
| 5 MB download | yes (slow, see B1) | yes | yes | yes (see C2) | yes | `responseInterceptor` needed (see G3) |

## 2. Benchmarks and code size

The `lucia_net, net.stream() download` row is the same lucia_net client using its
streaming path, `net.stream()` read into a `BytesBuilder`. It only measures the
5 MB download.

| Client | lines | classes | seq req/s JIT | par req/s JIT | 5 MB ms JIT | seq req/s AOT | par req/s AOT | 5 MB ms AOT | peak RSS growth, 5x5 MB (median of 3) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| lucia_net | 97 | 2 | 919 | 1146 | 61.2 | 4187 | 10333 | 54.7 | 130.3 MB |
| http | 103 | 1 | 1303 | 1646 | 12.3 | 4777 | 11361 | 4.5 | 54.9 MB |
| dio | 148 | 4 | 736 | 1103 | 4.3 | 3743 | 8332 | 3.0 | 42.9 MB |
| chopper | 151 | 5 | 691 | 760 | 4.3 | 3932 | 8515 | 2.8 | 49.0 MB |
| retrofit | 167 | 5 | 653 | 1023 | 5.2 | 4095 | 8610 | 3.3 | 43.8 MB |
| GetConnect | 96 | 1 | 993 | 1050 | 4.3 | n/a | n/a | n/a | 44.5 MB |
| lucia_net, net.stream() download | | | | | 3.8 | | | 2.5 | |

How to read these numbers:
- seq = 1,000 sequential small GETs. par = 1,000 GETs through a pool of 16.
- JIT numbers are from the flutter_tester debug VM. AOT numbers are closer to a
  release app. Run-to-run noise is about ±10–15%, so differences under about 15%
  are not meaningful.
- The RSS numbers are noisy too. lucia_net's three runs were 106, 130 and 278 MB.
  The other clients stayed within 37–61 MB.

What the benchmarks show:
- **Throughput:** package:http is the fastest. lucia_net, which runs on top of
  package:http, is 9–12% behind it in AOT. That is close to the noise, but it was
  behind in every run. Against dio, chopper and retrofit in AOT, lucia_net is
  20–24% ahead on parallel requests but only 2–12% ahead on sequential ones, which
  is within the noise.
- **5 MB download into memory: lucia_net loses clearly.** It takes about 55 ms in
  AOT, against 3–5 ms for the others, and its peak RSS growth is about 2.5–3 times
  higher. The cause is bug B1 below. lucia_net's own `net.stream()` path is the
  fastest of all (2.5 ms), so the transport is fine; the problem is in `send()`.
- **Code size:** GetConnect (96 lines) and lucia_net (97) are tied for the
  smallest. 14 of lucia_net's lines are the retry loop it needs because the
  built-in retry skips HTTP 500 (B3). Without that loop it would be about 83 lines.
  GetConnect only gets that short through workarounds: cancel by force-closing a
  per-call client, and errors read by matching strings.

## 3. Feature table

Each entry was checked in the package sources in `~/.pub-cache` and in its pub.dev
API, and in our tests where noted.

| Feature | lucia_net | http | dio | chopper | retrofit | GetConnect |
|---|---|---|---|---|---|---|
| Interceptors | yes: `Interceptor` with onRequest, onResponse and onError (net.dart:231) | no: you wrap `BaseClient` yourself | yes, plus `QueuedInterceptor` | yes: chain-based `Interceptor` | through dio | request and response modifiers |
| Retry built in | yes, limited: safe methods; offline, timeout, 429/502/503/504; exponential; Retry-After. **No 500, no predicate.** | yes: `RetryClient` (retry.dart). Default retries 503 only, but `when` and `whenError` are configurable. | no (dio_smart_retry is third party) | no | no | no (only `maxAuthRetries`) |
| Cancel | yes: `CancelToken`, and store-task restart or dispose. Socket close verified. | yes: `Abortable*Request` | yes: `CancelToken` | yes: `@AbortTrigger`, but not together with `timeout:` | yes: `@CancelRequest` | **no per-request cancel** |
| Single-flight token refresh | yes: `AuthInterceptor` shares one refresh. No token comparison (B4). | no | no (manual; `QueuedInterceptor` helps) | `Authenticator` hook, no single-flight | no | authenticator hook, no single-flight |
| Typed errors | yes: sealed `NetError` with 6 types, plus `isBug` | partial: `ClientException`, `RequestAbortedException`; a bad status is not an error | `DioException` + `DioExceptionType` enum | partial: does not throw on non-2xx; `ChopperHttpException` via `bodyOrThrow` | `DioException` | no: a null-status `Response` with text, or `GetHttpException` (string) |
| Caching | yes: `MemoryNetCache` and a `NetCache` interface; ETag/304, max-age, stale-when-offline | no | no (dio_cache_interceptor is third party) | no | no (`@CacheControl` only sets the header) | no |
| Upload/download progress | both (`onSend`, `onReceive`) | no | both | no | both (`@SendProgress`, `@ReceiveProgress`) | upload only |
| Mocking for tests | `FakeTransport` (testing.dart) | `MockClient` (testing.dart) | custom `HttpClientAdapter` (no built-in mock) | any `http.Client`, so `MockClient` works | dio adapter | `MockClient` is in `src/`, not exported; inject it with `GetHttpClient(customClient:)` |
| Offline queue | **no** (only stale cache reads) | no | no | no | no | no |
| State-management integration | yes: requests are cancelled when a Lucia store task restarts or the store is disposed; `isBug` sends errors to logging or crash reporting | no | no | no | no | GetX lifecycle only (disposed in `onClose`); no loading or error state |
| Code generation | no | no | no | yes (build_runner) | yes (build_runner) | no |

## 4. Where lucia_net loses (bugs and limits, with file:line)

All paths are under `~/Desktop/Lucia/packages/lucia_net/lib/src/`. I did not modify
Lucia. Repros for B2–B6 are in `test/lucia_net_findings_test.dart`, and all of
them pass, which means they confirm the behaviour.

- **B1, performance bug.** `net.dart:1055-1069` (`_Call.readAll`) collects the body
  into a growable `<int>[]` with `addAll` for every chunk. The other clients use
  `Uint8List` buffers. Measured cost for 5 MB: 55 ms AOT and 61 ms JIT, against
  2.5 to 3.8 ms through lucia_net's own `stream()`. Peak RSS growth is about 130 MB
  against about 45 MB for the other clients. The same list is then stored as-is in
  `NetResponse.bytes` and in `CacheEntry.body`.
  - Repro: `flutter test test/bench_test.dart` and compare the `lucia_net` row
    with the `lucia_net (stream download)` row.
  - Fix: use `BytesBuilder(copy: false)` and return `takeBytes()`.
- **B2.** `net.dart:666-669`: while waiting between retries, `send()` sleeps
  through the whole wait and only then checks the `CancelToken`. With a 2 s retry
  delay, a cancel at 100 ms was noticed after 2,006 ms (test F2).
  - Fix: race the delay with `cancel.whenCancelled`, and with the run-cancel hook.
- **B3, design limit.** `net.dart:683-703`: the set of retryable statuses is
  hard-coded to {429, 502, 503, 504}. `RetryPolicy` (lucia core
  `async.dart:247`) has only `times` and `delay`, with no predicate. So HTTP 500 is
  never retried (test F1). `Interceptor.onError` cannot replace it either, because
  it re-sends at most once (`net.dart:643-654`). Our client needed its own loop.
  Note that package:http's `RetryClient` takes a `when` predicate.
- **B4.** `net.dart:293-303`: `AuthInterceptor.onError` does not record which
  token the failed request carried. If a 401 for an old token arrives after a
  refresh has finished, it refreshes again. Test F3 got 2 refreshes for 2
  concurrent requests, one of which was slow.
  - Fix: compare the sent `authorization` header with the current token, and just
    re-send if they differ.
- **B5.** `net.dart:643`: after one interceptor has recovered a request (for
  example a token refresh followed by a re-send), a failure of the re-sent request
  is never passed to any interceptor's `onError`. A logging or metrics interceptor
  misses the final error. Test F4 saw `req, err, req`, with no second `err`.
- **B6.** `net.dart:735-765`: `Net.stream()` runs `onRequest` but never `onError`,
  so a 401 on a streamed download does not trigger the `AuthInterceptor` refresh
  (test F5). Retry is also skipped. The doc says "no cache, no retry" but does not
  mention auth.
- **Note.** `net.dart:347-351, 688`: by default it retries GET 2 times on
  `NetTimeout`, with a 30 s timeout per attempt. A dead endpoint can therefore
  hold a GET for over 90 s before it fails. That is a debatable default; dio and
  http do not retry timeouts.

## 5. Problems found in the other libraries

These came up while writing the same client for each:

- **C1, chopper.** `@AbortTrigger` cannot be combined with a method `timeout:`
  (stated in annotations.dart:833), and chopper has no client-wide timeout. Our
  wrapper builds the timeout from a timer plus the abort trigger.
- **C2, chopper.** With the client-wide `JsonConverter`, a method returning
  `Response<Stream<List<int>>>` fails with
  `type 'ByteStream' is not a subtype of type 'String'`. The fix is to opt that
  method out with `@FactoryConverter(response: ...)`.
- **R1, retrofit_generator 10.3.4.** When a method has both `@DioOptions()` and
  `@CancelRequest()`, cancelling had no effect: the call ran for the full 3 s.
  Without `@DioOptions` it cancels correctly. This is measured behaviour; per the
  rules I did not open the generated file to confirm the cause.
- **G1, GetConnect.** There is no per-request cancel. Also, the timeout only covers
  the time until the headers arrive (http_request_io.dart:399-402); reading the
  body has no limit.
- **G2, GetConnect.** The `decoder` also runs on error bodies, such as 401 and 500.
  A `fromJson` that throws a `TypeError` escapes, because body_decoder.dart catches
  only `Exception`. You have to decode after checking the status yourself.
- **G3, GetConnect.** By default every body is decoded as UTF-8 text, so a binary
  download fails with a `FormatException` turned into a null status. Reading raw
  bytes needs a `responseInterceptor`. Separately, package:get imports Flutter, so
  GetConnect cannot run in pure Dart or AOT CLI programs.

## 6. Summary

lucia_net comes out ahead on the built-in feature set:
- typed sealed errors
- cancellation tied to Lucia store tasks
- a shared token refresh
- an HTTP cache with offline fallback
- progress in both directions
- a fake transport for tests

It also has the second-smallest client code (97 lines, tied with GetConnect at 96).
For small requests it is 9–12% behind raw package:http (in every run, though
close to the noise). It is 20–24% ahead of dio, chopper and retrofit on parallel
requests and about level with them on sequential ones.

It **loses clearly on in-memory downloads** (B1: about 15 times slower and about 3
times more memory than every other client) and on **retry flexibility** (B3: no
500 and no predicate). It also has four correctness gaps (B2, B4, B5, B6) that the
hand-written dio and http clients avoid or can be fixed to avoid. None of the
libraries has an offline request queue.
