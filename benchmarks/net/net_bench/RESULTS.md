<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# lucia_net vs package:http vs dio: separate-process benchmark

Measured 2026-12-19 on this Mac (Apple Silicon, 11 cores, shared with other
jobs, load 8 to 12). Dart 3.14.0, AOT (`dart compile exe`). http 1.7.0,
dio 5.11.1. Median of 5 rounds; each row is one fresh process per client per
round, clients interleaved (order reversed every round), every round under
the shared bench lock.

- `lucia_net`: this round's lucia_net (own HTTP/1.1 engine, JSON decode
  while the body arrives on slow links, synchronous cancel, WebSocket).
- `lucia_net_before`: lucia_net as it was before (backups `*.pre_net`),
  on `dart:io` HttpClient.
- `raw`: `dart:io` HttpClient used directly (the floor http and dio sit on).
- Server: `bin/fast_server.dart`, its own process, 4 isolates sharing one
  socket, canned responses, keep-alive. At 64 concurrent requests the client
  isolate is at 100% CPU, so the server is no longer the limit.
- Each client set up for best throughput per its docs: http shares one
  `Client` and decodes with the fused utf8+json decoder; dio uses
  `FusedTransformer`; lucia_net uses `Net()` defaults (retry off only for the
  timeout row: lucia_net retries a timed-out GET twice by default, http and
  dio never do). None of them pipelines HTTP/1.1 (dart:io does not; neither
  does lucia_net's engine): concurrency is parallel keep-alive connections.

Run: `python3 tool/run.py 5` then `python3 tool/table.py`.
Raw data: `results/net_bench.json`.

| Row | lucia_net | lucia_net_before | http | dio | raw | lucia_net vs best other |
|---|---:|---:|---:|---:|---:|---|
| Sequential GET, req/s | 14,015 | 11,712 | 11,885 | 10,837 | 12,123 | win ×1.18 vs http |
| Sequential CPU, µs/request | 51.5 | 79.5 | 78.0 | 90.0 | 76.0 | win ×1.51 vs http |
| 16 concurrent, req/s | 29,177 | 17,731 | 17,830 | 23,198 | 18,204 | win ×1.26 vs dio |
| 16 concurrent CPU, µs/request | 41.8 | 64.8 | 65.2 | 56.0 | 63.2 | win ×1.34 vs dio |
| 64 concurrent, req/s | 29,544 | 17,617 | 18,121 | 23,587 | 18,162 | win ×1.25 vs dio |
| 64 concurrent CPU, µs/request | 40.8 | 65.8 | 65.2 | 53.8 | 63.5 | win ×1.32 vs dio |
| 5 MiB download, ms | 1.38 | 1.42 | 2.17 | 1.47 | 1.47 | win ×1.07 vs dio |
| JSON 4.6 MB → 20,000 models, ms | 19.9 | 18.2 | 19.2 | 21.0 | 20.8 | tie ×0.96 vs http |
| JSON CPU, ms | 24.7 | 26.0 | 25.3 | 29.3 | 25.3 | tie ×1.03 vs http |
| JSON over a ~32 MB/s link (~145 ms transfer), ms | 208 | 238 | 236 | 203 | 236 | tie ×0.98 vs dio |
| 10 MiB upload, ms | 2.29 | 2.16 | 45.1 | 20.6 | 1.96 | win ×9.00 vs dio |
| 10 MiB upload CPU, ms | 2.00 | 2.00 | 44.5 | 20.5 | 1.50 | win ×10.25 vs dio |
| Peak RSS growth, 5× 5 MiB download, MB | 26.8 | 35.8 | 106 | 51.0 | 24.7 | win ×1.90 vs dio |
| Peak RSS growth, 5× JSON decode, MB | 74.7 | 79.8 | 96.8 | 85.9 | 75.1 | win ×1.15 vs dio |
| Peak RSS growth, 5× 10 MiB upload, MB | 10.2 | 10.3 | 40.4 | 74.4 | 10.3 | win ×3.96 vs http |
| Cancel → call fails, ms | 0.125 | 0.135 | 0.091 | 0.195 | n/a | loss ×0.73 vs http |
| Cancel → server sees close, ms | 0.410 | 0.321 | 0.376 | 0.476 | n/a | loss ×0.92 vs http |
| Retry 503,503,200 (waits 150 ms): overhead, ms | 8.66 | 8.76 | 8.00 | 9.77 | n/a | loss ×0.92 vs http |
| 100 ms timeout fires late by, ms | 2.07 | 2.21 | 2.84 | 3.92 | n/a | win ×1.37 vs http |
| Timeout → socket closed, late by, ms | 2.31 | 2.50 | 3.12 | 3.97 | n/a | win ×1.35 vs http |

## Cancel and retry, re-run after the cancel change (9 rounds)

After the 5-round table, the dart:io transport fails a stopped call first
and closes its socket 8 microtasks later (after the error has reached the
caller). Re-run with 9 interleaved rounds (min / median / max, ms;
`results/cancel_retry_9rounds.json`):

| Row | lucia_net | http | dio |
|---|---|---|---|
| Cancel → call fails | 0.015 / **0.018** / 0.022 | 0.029 / 0.036 / 0.065 | 0.056 / 0.077 / 0.107 |
| Cancel → server sees close | 0.144 / 0.201 / 0.303 | 0.144 / 0.166 / 0.260 | 0.169 / 0.204 / 0.351 |
| Retry 503,503,200 overhead | 4.77 / 5.01 / 5.63 | 4.90 / 5.07 / 6.05 | 5.08 / 5.69 / 7.06 |

"Call fails" is now twice as fast as http. "Server sees close" has the same
minimum as http; the median is 0.035 ms behind (the close now comes after
the caller has its error). Retry overhead is level with http and ahead of dio.

## Honest notes

- Cancel → server sees close: see above, 0.035 ms behind http at the median.
- JSON on loopback: decode-bound for everyone (same SDK parser); a tie. On
  a ~32 MB/s link lucia_net decodes while the body arrives (208 ms vs 236 ms
  for http), level with dio's FusedTransformer (203 ms).
- Memory rows are peak RSS growth sampled every 1 ms; GC timing makes them
  noisy (±15%).


## 2026-12-19 (evening): remote bench Mac, after the JSON decoder work

Measured on the second Mac (M2 Pro, 10 cores, Dart 3.14.3, AOT) through
`lucia-bench-remote/run.sh --bench`: 9 interleaved rounds, each row a fresh
process per client per round. Numbers are min / **median** / max. Absolute
values differ from the work-Mac tables above; compare only inside this
table. Run: `NET_BENCH_REMOTE=1 python3 tool/run.py 9 <out> lucia_net,http,dio,raw`,
table: `python3 tool/table3.py results/net_bench_remote_2026-12-19.json`.
Verdict: "win" only when the medians differ by more than 5% and the
min-max ranges do not overlap.

| Row | lucia_net | http | dio | raw | lucia_net vs best other |
|---|---|---|---|---|---|
| Sequential GET, req/s | 19,865 / **20,273** / 20,361 | 16,224 / **16,542** / 16,951 | 13,754 / **13,844** / 14,016 | 15,966 / **16,787** / 17,219 | win ×1.23 vs http |
| Sequential CPU, µs/request | 29.0 / **29.5** / 32.0 | 49.5 / **49.5** / 50.5 | 60.5 / **60.5** / 61.0 | 45.0 / **46.5** / 49.5 | win ×1.68 vs http |
| 16 concurrent, req/s | 45,238 / **49,234** / 49,521 | 26,815 / **28,396** / 28,667 | 9,216 / **25,967** / 26,591 | 11,673 / **30,940** / 31,861 | win ×1.73 vs http |
| 16 concurrent CPU, µs/request | 27.0 / **27.2** / 27.5 | 48.2 / **48.8** / 50.5 | 45.5 / **46.0** / 60.2 | 44.2 / **45.2** / 55.0 | win ×1.69 vs dio |
| 64 concurrent, req/s | 27,226 / **48,829** / 49,855 | 18,259 / **28,511** / 28,734 | 6,132 / **26,563** / 27,647 | 14,630 / **30,740** / 31,004 | win (ranges overlap) ×1.71 vs http |
| 64 concurrent CPU, µs/request | 27.0 / **27.5** / 27.8 | 43.8 / **48.5** / 50.0 | 43.5 / **44.8** / 56.8 | 30.8 / **45.2** / 45.8 | win ×1.63 vs dio |
| 5 MiB download, ms | 1.72 / **1.94** / 5.08 | 2.67 / **3.13** / 5.85 | 1.59 / **1.97** / 4.25 | 1.59 / **1.88** / 3.01 | tie ×1.02 vs dio |
| JSON 4.6 MB → 20,000 models, ms | 15.5 / **17.0** / 36.4 | 21.9 / **23.9** / 33.5 | 23.5 / **24.1** / 27.9 | 20.1 / **21.8** / 25.6 | win (ranges overlap) ×1.41 vs http |
| JSON CPU, ms | 36.7 / **43.3** / 54.7 | 27.3 / **30.7** / 43.3 | 34.0 / **35.3** / 40.7 | 26.0 / **28.0** / 32.7 | behind (ranges overlap) ×0.71 vs http |
| JSON over a ~32 MB/s link (~145 ms transfer), ms | 207 / **215** / 219 | 252 / **258** / 260 | 207 / **208** / 294 | 247 / **261** / 291 | tie ×0.97 vs dio |
| 10 MiB upload, ms | 2.24 / **2.49** / 3.91 | 55.4 / **56.1** / 133 | 9.39 / **9.88** / 13.7 | 2.28 / **2.45** / 13.5 | win ×3.96 vs dio |
| 10 MiB upload CPU, ms | 1.50 / **2.00** / 2.50 | 55.5 / **56.0** / 92.5 | 9.50 / **10.0** / 14.5 | 1.50 / **2.00** / 2.50 | win ×5.00 vs dio |
| Peak RSS growth, 5× 5 MiB download, MB | 22.0 / **25.9** / 30.0 | 36.3 / **85.9** / 113 | 29.3 / **32.5** / 49.3 | 24.7 / **26.7** / 48.7 | win (ranges overlap) ×1.25 vs dio |
| Peak RSS growth, 5× JSON decode, MB | 76.1 / **87.4** / 189 | 75.3 / **78.6** / 170 | 71.8 / **103** / 109 | 71.1 / **84.4** / 107 | behind (ranges overlap) ×0.90 vs http |
| Peak RSS growth, 5× 10 MiB upload, MB | 10.2 / **10.2** / 10.2 | 40.3 / **40.4** / 40.4 | 73.9 / **74.4** / 74.5 | 10.3 / **10.3** / 10.3 | win ×3.96 vs http |
| Cancel → call fails, ms | 0.035 / **0.045** / 0.051 | 0.052 / **0.078** / 0.087 | 0.128 / **0.176** / 0.194 | n/a | win ×1.73 vs http |
| Cancel → server sees close, ms | 0.199 / **0.345** / 0.399 | 0.168 / **0.295** / 0.328 | 0.238 / **0.388** / 0.431 | n/a | behind (ranges overlap) ×0.86 vs http |
| Retry 503,503,200 (waits 150 ms): overhead, ms | 6.22 / **7.50** / 7.92 | 7.13 / **7.62** / 8.15 | 6.81 / **8.14** / 8.75 | n/a | tie ×1.02 vs http |
| 100 ms timeout fires late by, ms | 1.79 / **1.92** / 2.19 | 2.80 / **2.92** / 3.20 | 3.85 / **4.03** / 4.26 | n/a | win ×1.52 vs http |
| Timeout → socket closed, late by, ms | 2.11 / **2.32** / 2.47 | 2.97 / **3.13** / 3.48 | 3.94 / **4.06** / 4.38 | n/a | win ×1.35 vs http |

What changed in lucia_net for this table (no API change; additions only):

- `json_fast.dart`: Lucia's own one-pass UTF-8 JSON decoder for whole
  bodies on the VM. Same values as the SDK (int/double, -0.0, map key
  order, lone surrogates); short ASCII strings and keys are interned per
  body; doubles with up to 15 digits and |exponent| <= 22 are built exactly
  (Clinger fast path), others via `double.parse`. Anything unusual (BOM,
  `-0`, 19+ digit integers, depth > 512, any error) is handed back to the
  SDK decoder, so errors stay the SDK's. Differential tests against the SDK:
  `test/json_fast_test.dart` (random documents, 20,000 random numbers,
  malformed UTF-8, every grammar edge).
- `json_decode_io.dart`: a body >= 1 MiB that is a top-level array of
  objects/arrays is cut at element commas and decoded on up to 3 helper
  isolates plus the calling one (results come back with `Isolate.exit`, no
  copy). Each slice must decode to its end from a known-good start, which
  proves the next cut is a real element boundary; any failure re-decodes
  the whole body on one isolate. `fromJson` still runs on the caller.
  Web keeps `JSON.parse`.

A/B on the same machine (9 rounds, `tool/variants.py`; JSON row ms,
min/median/max): SDK decoder 19.6 / 22.7 / 26.9; one-pass decoder alone
21.3 / 22.4 / 24.9 (peak RSS 63 MB vs http 90); one-pass + 1 helper
18.3 / 19.9 / 22.4; + 3 helpers (default) 15.6 / 17.5 / 19.4.

Honest notes:

- JSON CPU goes up (43 ms vs http 31): the helper isolates trade CPU for
  wall time. Peak RSS for 5 decodes is level with http within noise (87 vs
  79 MB median, ranges 76-189 vs 75-170); the one-pass decoder alone would
  use 63 MB but be only x1.1 faster.
- JSON over a ~32 MB/s link: still level with dio (215 vs 208, same 207
  minimum). lucia_net already decodes while the body arrives; the row is
  bound by the transfer time, so no decoder can win it by a margin.
- 5 MiB download: a tie (1.94 vs dio 1.97, raw dart:io 1.88). Every client
  does one copy of the body into one buffer on top of the same socket
  reads; the per-chunk path has no extra work left to cut. Beating it
  would need a different socket read path or a non-contiguous `bytes`
  list (an API change), so it is reported as a tie.
- Retry overhead: a tie (7.50 vs http 7.62); it is two timer waits, and
  every client uses a plain `Timer`.
- Cancel -> server sees close: this table was taken before the
  close-first change (the socket is now destroyed in the cancel's own
  turn, bookkeeping 8 microtasks later). That change was not measured by
  me; the row now belongs to another agent.

## 2026-12-19 (night): tie and behind rows, remote bench Mac

Second Mac, 9 interleaved rounds, a fresh process per client per round,
min / **median** / max. Run: `NET_BENCH_REMOTE=1 python3 tool/run.py 9
results/net_bench_remote_nettie.json lucia_net,http,dio,raw
download,json,json_slow,retry,mem_json,cancel`, then `tool/table3.py`.
Note: a lucia_net test run started on the remote while this bench was
running.

| Row | lucia_net | http | dio | raw | lucia_net vs best other |
|---|---|---|---|---|---|
| 5 MiB download, ms | 1.61 / **1.80** / 2.16 | 2.58 / **2.67** / 2.72 | 1.64 / **1.69** / 1.76 | 1.55 / **1.60** / 1.71 | behind (ranges overlap) ×0.94 vs dio |
| JSON 4.6 MB → 20,000 models, ms | 19.8 / **20.5** / 21.6 | 22.0 / **23.7** / 24.3 | 22.3 / **23.2** / 23.6 | 20.6 / **22.1** / 23.4 | win ×1.13 vs dio |
| JSON CPU, ms | 23.3 / **25.3** / 26.7 | 28.0 / **30.0** / 32.0 | 30.0 / **32.0** / 35.3 | 26.0 / **28.0** / 32.7 | win ×1.18 vs http |
| JSON over a ~32 MB/s link, ms | 210 / **213** / 224 | 254 / **257** / 260 | 204 / **209** / 211 | 254 / **260** / 262 | tie ×0.98 vs dio |
| Peak RSS growth, 5× JSON decode, MB | 63.2 / **81.2** / 91.7 | 74.5 / **90.4** / 136 | 73.6 / **85.5** / 106 | 70.6 / **72.5** / 86.9 | win (ranges overlap) ×1.05 vs dio |
| Cancel → call fails, ms | 0.065 / **0.068** / 0.101 | 0.042 / **0.049** / 0.088 | 0.121 / **0.132** / 0.149 | n/a | behind (ranges overlap) ×0.72 vs http |
| Cancel → server sees close, ms | 0.153 / **0.178** / 0.293 | 0.146 / **0.164** / 0.297 | 0.225 / **0.244** / 0.311 | n/a | behind (ranges overlap) ×0.92 vs http |
| Retry 503,503,200 overhead, ms | 1.25 / **1.50** / 1.69 | 7.38 / **7.58** / 7.80 | 7.74 / **8.11** / 8.24 | n/a | win ×5.06 vs http |

Changes (no public API change):

- Retry wait (`net.dart` `_wait`): the OS fires a timer 1 to 3 ms after it
  is due, and that lateness was almost all of the overhead. Each request
  in the retry path costs about 0.1 ms. The first timer is now set 2.5 ms
  early; then the real clock decides, and a remainder under 1 ms runs on
  zero-length timers. A retry never starts before its delay. Under fake
  time (widget tests) the wait is still exactly the delay, which a test
  checks. A/B (9 rounds, `tool/variants.py`), overhead median: old 7.33,
  1.0 ms early 5.35, 1.5 ms early 3.64, 2.5 ms early 2.07 ms.
- JSON: a fast-arriving body under 8 MiB is now decoded in one pass on
  the calling isolate, not on 3 helper isolates. A/B JSON row (wall / CPU
  medians, ms): 3 helpers with `Isolate.run` 15.6 / 40.7; 3 pre-started
  helpers 15.1 / 32.0; 2 helpers 19.4 / 34.0; 1 helper 22.4 / 28.0; one
  pass 20.1 / 24.0 (http 21.7 / 28.0). Only one pass wins both wall and
  CPU, and it also gives the lowest peak RSS.
- Bodies of 8 MiB and over still use helpers. The helpers are now started
  ahead of time, get their slice as `TransferableTypedData` (one copy, not
  two) and hand back with `Isolate.exit`. That cut the helpers' CPU by 21%
  (40.7 → 32.0 ms) at the same wall time.
- Fix: a helper isolate has its own `jsonFallback`, so a slice that failed
  on a helper threw a TypeError instead of the SDK's error. Helpers now
  report failure as null, and the SDK decodes again (test added).

Tried and dropped:

- A reset on close (SO_LINGER 0) for cancel: server sees close went from
  0.223 to 0.418 ms (worse).
- A smaller slow-link decode step: no change.

Honest notes:

- 5 MiB download is still a tie, slightly behind dio. dart:io's async
  sockets always allocate a new list per read (there is no read into a
  caller's buffer), and lucia_net already copies each chunk straight into
  one buffer of content-length size. Beating dio would need the engine
  moved to `RawSocket` with capped reads, which touches the socket-close
  path.
- JSON over a ~32 MB/s link is bound by the transfer: lucia_net and dio
  share the same ~204-210 ms floor, so no client can win it by 5%.
- Cancel → server sees close: none of the variants moved it beyond noise
  (0.17-0.27 ms medians across builds, against http 0.16-0.32 across
  runs). No client-side hop is left; the rest is the I/O thread and the
  server.
- Cancel → call fails went from 0.045 (earlier table) to 0.068 ms. This
  round did not touch that path; within this run's A/B the medians ranged
  from 0.07 to 0.13 ms across builds that differ only in retry and JSON
  code, so it is noise or a change made elsewhere.

### Re-run on a quiet machine, all rows (2026-12-19, 23:00)

Same final code, priority lane, nothing else running (checked at start and
every 5 minutes). 9 rounds. `results/net_bench_remote_nettie2.json`.

| Row | lucia_net | http | dio | raw | lucia_net vs best other |
|---|---|---|---|---|---|
| Sequential GET, req/s | 20,236 / **20,283** / 20,439 | 16,244 / **16,647** / 16,859 | 13,932 / **13,972** / 14,087 | 16,839 / **16,964** / 17,125 | win ×1.22 vs http |
| Sequential CPU, µs/request | 28.5 / **29.0** / 29.5 | 48.5 / **49.0** / 50.0 | 59.5 / **59.5** / 60.0 | 46.0 / **46.0** / 46.5 | win ×1.69 vs http |
| 16 concurrent, req/s | 48,867 / **49,307** / 49,707 | 28,467 / **28,520** / 28,800 | 25,339 / **26,349** / 26,512 | 31,017 / **31,157** / 31,369 | win ×1.73 vs http |
| 16 concurrent CPU, µs/request | 27.2 / **27.2** / 27.5 | 48.0 / **48.2** / 48.8 | 45.2 / **45.5** / 47.2 | 44.8 / **45.0** / 45.2 | win ×1.67 vs dio |
| 64 concurrent, req/s | 48,729 / **49,167** / 49,896 | 28,491 / **28,623** / 29,063 | 26,475 / **27,260** / 28,051 | 30,795 / **31,126** / 31,327 | win ×1.72 vs http |
| 64 concurrent CPU, µs/request | 27.0 / **27.5** / 27.5 | 47.5 / **48.2** / 48.5 | 43.0 / **43.8** / 45.0 | 44.8 / **45.2** / 45.8 | win ×1.59 vs dio |
| 5 MiB download, ms | 1.63 / **1.78** / 1.83 | 2.63 / **2.69** / 2.82 | 1.56 / **1.74** / 1.81 | 1.60 / **1.69** / 1.78 | tie ×0.98 vs dio |
| JSON 4.6 MB → 20,000 models, ms | 20.3 / **20.6** / 21.5 | 20.7 / **22.2** / 24.0 | 21.8 / **23.5** / 24.3 | 19.2 / **22.2** / 23.7 | win (ranges overlap) ×1.08 vs http |
| JSON CPU, ms | 22.7 / **26.0** / 28.7 | 26.0 / **28.0** / 31.3 | 30.7 / **34.7** / 37.3 | 24.7 / **27.3** / 34.0 | win (ranges overlap) ×1.08 vs http |
| JSON over a ~32 MB/s link, ms | 206 / **213** / 224 | 249 / **255** / 257 | 202 / **206** / 209 | 244 / **258** / 260 | tie ×0.97 vs dio |
| 10 MiB upload, ms | 2.25 / **2.33** / 2.51 | 54.4 / **55.4** / 56.1 | 9.18 / **9.71** / 10.4 | 2.19 / **2.38** / 2.43 | win ×4.16 vs dio |
| 10 MiB upload CPU, ms | 1.50 / **1.50** / 2.00 | 54.5 / **55.5** / 56.0 | 9.50 / **10.0** / 10.5 | 1.50 / **1.50** / 2.00 | win ×6.67 vs dio |
| Peak RSS growth, 5× 5 MiB download, MB | 23.5 / **26.8** / 31.7 | 65.7 / **90.2** / 110 | 31.6 / **37.6** / 45.1 | 24.0 / **26.4** / 54.1 | win (ranges overlap) ×1.40 vs dio |
| Peak RSS growth, 5× JSON decode, MB | 58.8 / **80.9** / 88.2 | 75.2 / **135** / 173 | 72.2 / **82.8** / 107 | 71.3 / **84.4** / 110 | tie ×1.02 vs dio |
| Peak RSS growth, 5× 10 MiB upload, MB | 10.2 / **10.2** / 10.2 | 40.3 / **40.4** / 40.4 | 74.3 / **74.4** / 74.4 | 10.2 / **10.3** / 10.3 | win ×3.96 vs http |
| Cancel → call fails, ms | 0.063 / **0.076** / 0.132 | 0.041 / **0.050** / 0.060 | 0.122 / **0.135** / 0.144 | n/a | loss ×0.66 vs http |
| Cancel → server sees close, ms | 0.150 / **0.168** / 0.376 | 0.146 / **0.159** / 0.234 | 0.232 / **0.245** / 0.279 | n/a | behind (ranges overlap) ×0.95 vs http |
| Retry 503,503,200 overhead, ms | 1.34 / **1.51** / 2.07 | 7.40 / **7.64** / 8.25 | 7.70 / **7.90** / 8.49 | n/a | win ×5.06 vs http |
| 100 ms timeout fires late by, ms | 1.86 / **2.55** / 2.63 | 2.72 / **2.87** / 3.60 | 3.83 / **3.90** / 4.06 | n/a | win ×1.13 vs http |
| Timeout → socket closed, late by, ms | 2.05 / **2.64** / 2.73 | 2.86 / **3.06** / 3.75 | 3.85 / **3.97** / 4.06 | n/a | win ×1.16 vs http |

### Cancel: why call-fails got slower, and the trade with server-close

The retry and JSON changes are not on the cancel path. `_wait` runs only
after a failure that is not a cancel, and helper isolates start only for
JSON bodies of 8 MiB and up. In the evening A/B the build without them
(old) was also at 0.103 ms. The cause is the close-first change: the
socket is destroyed synchronously inside the cancel, before the error is
delivered. A/B, 15 rounds (`tool/variants.py 15 cancel`), min / median /
max ms:

| Build | call fails | server sees close |
|---|---|---|
| close first (kept) | 0.057 / **0.065** / 0.088 | 0.139 / **0.163** / 0.250 |
| close 1 microtask later | 0.042 / **0.052** / 0.064 | 0.147 / **0.170** / 0.215 |
| close 3 microtasks later | 0.028 / **0.037** / 0.052 | 0.168 / **0.204** / 0.324 |
| close 8 microtasks later | 0.028 / **0.034** / 0.046 | 0.167 / **0.196** / 0.251 |
| http | 0.044 / **0.050** / 0.060 | 0.147 / **0.170** / 0.257 |
| dio | 0.119 / **0.134** / 0.170 | 0.220 / **0.265** / 0.326 |

No order wins both rows. Failing first wins call-fails (0.037 vs 0.050)
and loses server-close (0.204 vs 0.170). Closing first ties server-close
and loses call-fails. Row 76 (server-close) was the priority, so the
close-first order stays.

## 2026-12-20 (netties2): every row, 15 rounds, remote bench Mac

Second Mac, 15 interleaved rounds, a fresh process per client per round,
min / **median** / max, nothing else running in the bench queue. Run in
two bench jobs (each under the 45 min cap):
`NET_BENCH_REMOTE=1 python3 tool/run.py 15 results/net_bench_remote_netties2_a.json lucia_net,http,dio,raw seq,par16,par64,download,json,json_slow,upload`
and the same with `_b.json` and
`mem_download,mem_json,mem_upload,cancel,retry,timeout`; tables by
`tool/table3.py`. Verdict "win" = medians more than 5% apart AND ranges apart.

| Row | lucia_net | http | dio | raw | lucia_net vs best other |
|---|---|---|---|---|---|
| Sequential GET, req/s | 20,161 / **20,364** / 21,132 | 16,538 / **16,690** / 16,895 | 13,902 / **14,048** / 14,128 | 16,746 / **16,983** / 17,166 | win ×1.22 vs http |
| Sequential CPU, µs/request | 27.5 / **28.5** / 29.0 | 48.5 / **48.5** / 49.5 | 59.0 / **59.5** / 60.0 | 46.0 / **46.0** / 47.0 | win ×1.70 vs http |
| 16 concurrent, req/s | 49,863 / **50,586** / 51,251 | 28,199 / **28,475** / 28,703 | 25,564 / **26,105** / 26,491 | 30,687 / **31,007** / 31,289 | win ×1.78 vs http |
| 16 concurrent CPU, µs/request | 26.5 / **26.8** / 27.2 | 48.2 / **48.5** / 49.0 | 45.2 / **46.0** / 46.8 | 44.5 / **45.0** / 45.8 | win ×1.72 vs dio |
| 64 concurrent, req/s | 50,124 / **50,374** / 51,210 | 28,173 / **28,638** / 28,876 | 26,566 / **27,412** / 27,845 | 30,903 / **31,140** / 31,349 | win ×1.76 vs http |
| 64 concurrent CPU, µs/request | 26.8 / **27.0** / 27.2 | 47.8 / **48.2** / 48.8 | 43.0 / **44.0** / 45.0 | 44.8 / **45.0** / 45.2 | win ×1.63 vs dio |
| 5 MiB download, ms | 1.09 / **1.40** / 1.58 | 2.59 / **2.77** / 2.98 | 1.60 / **1.68** / 1.88 | 1.60 / **1.69** / 1.79 | win ×1.20 vs dio |
| JSON 4.6 MB → 20,000 models, ms | 17.4 / **17.6** / 18.1 | 21.8 / **22.8** / 24.1 | 21.9 / **23.7** / 25.0 | 19.5 / **22.4** / 24.2 | win ×1.30 vs http |
| JSON CPU, ms | 18.7 / **18.7** / 19.3 | 27.3 / **29.3** / 32.0 | 30.0 / **32.0** / 34.7 | 25.3 / **28.0** / 33.3 | win ×1.57 vs http |
| JSON over a ~32 MB/s link, ms | 203 / **205** / 206 | 242 / **252** / 257 | 202 / **206** / 211 | 241 / **257** / 261 | tie ×1.01 vs dio |
| 10 MiB upload, ms | 2.25 / **2.39** / 2.50 | 54.5 / **55.8** / 57.5 | 9.48 / **9.78** / 10.3 | 2.15 / **2.36** / 2.55 | win ×4.09 vs dio |
| 10 MiB upload CPU, ms | 1.50 / **2.00** / 2.00 | 54.5 / **56.0** / 57.5 | 10.0 / **10.0** / 10.5 | 1.50 / **1.50** / 2.00 | win ×5.00 vs dio |
| Peak RSS growth, 5× 5 MiB download, MB | 24.8 / **26.1** / 28.6 | 38.2 / **105** / 114 | 29.0 / **37.6** / 54.2 | 24.6 / **27.1** / 43.6 | win ×1.44 vs dio |
| Peak RSS growth, 5× JSON decode, MB | 61.7 / **67.4** / 68.2 | 74.1 / **90.0** / 138 | 74.1 / **75.9** / 103 | 70.2 / **72.6** / 140 | win ×1.13 vs dio |
| Peak RSS growth, 5× 10 MiB upload, MB | 10.2 / **10.2** / 10.2 | 40.3 / **40.4** / 40.4 | 74.4 / **74.4** / 74.5 | 10.2 / **10.3** / 10.3 | win ×3.95 vs http |
| Cancel → call fails, ms | 0.054 / **0.070** / 0.094 | 0.062 / **0.079** / 0.108 | 0.152 / **0.179** / 0.256 | n/a | win (ranges overlap) ×1.13 vs http |
| Cancel → server sees close, ms | 0.197 / **0.262** / 0.331 | 0.226 / **0.267** / 0.364 | 0.308 / **0.361** / 0.532 | n/a | tie ×1.02 vs http |
| Retry 503,503,200 overhead, ms | 1.77 / **2.01** / 2.26 | 7.62 / **7.92** / 8.41 | 8.25 / **8.62** / 8.99 | n/a | win ×3.93 vs http |
| 100 ms timeout fires late by, ms | 1.93 / **2.09** / 2.66 | 2.85 / **3.02** / 3.54 | 4.01 / **4.14** / 4.22 | n/a | win ×1.44 vs http |
| Timeout → socket closed, late by, ms | 2.13 / **2.40** / 2.83 | 3.06 / **3.28** / 3.76 | 4.05 / **4.17** / 4.37 | n/a | win ×1.37 vs http |

Changes (no public API change; files backed up as `*.pre_netties2`):

- `wire_io.dart` (new): the engine's socket is now a `RawSocket` behind a
  small `Wire` class with the part of `Socket` the engine uses (read
  stream, `add`, `addStream`, `destroy`, `done`, `setOption`); the close
  path code in `engine_io.dart` is unchanged (`socket.destroy()` is now
  `RawSocket.close()`, the same system call at the same point). Why: a
  probe showed a 5 MiB body arrives in 2 to 5 reads through `Socket`,
  and `RawSocket.read()` without a length loops and joins up to 4 MiB of
  reads with one more copy (SDK `socket_patch.dart`). `Wire` reads exactly
  what is available, at most 256 KiB per read. A/B, 9 rounds, download ms:
  256 KiB cap 1.36, 512 KiB 1.35, 1 MiB 1.49, 2 MiB 1.57, uncapped 1.92
  (dio 1.78). `read(n)` always with n = cap made every small answer pay for
  n bytes (seq 11,000 req/s instead of 20,800), so the cap applies only
  when more than 256 KiB is waiting.
- `getList` (`net.dart` `_ListOf`, `_Call._readList`;
  `json_fast.dart` `JsonElementReader`): a JSON array body of known length
  under 8 MiB is read element by element with Lucia's one-pass decoder;
  each element becomes a model at once and its map is dropped. The whole
  decoded tree is never held (peak RSS for 5 decodes 83 → 58 MB in the
  A/B), the maps die young (cheap for the GC), so wall and CPU fall
  (A/B: 20.1 → 18.0 ms wall, 22.7 → 19.3 ms CPU). On a slow link complete
  elements are read every 64 KiB that took over 0.5 ms to come, so the
  work left after the last byte is one step. Anything the fast path does
  not take (not an array, invalid JSON, `-0`, 19+ digit integers, BOM)
  goes to the SDK for the whole body, and only the elements not yet turned
  into models are taken from that, so `item` still runs once per element;
  a JSON error still wins over an `item` error. One documented difference:
  on a body that is broken further on, `item` has already run for the
  elements before the break (the call still fails with the decode error).
  Web keeps `JSON.parse` (the reader is VM only).
- Tests: `json_fast_test.dart` (reader against the SDK at every split
  size, hand-backs, a 2 MiB element) and `net_json_stream_test.dart`
  (getList: any split slow or fast, a hand-back midway calls `item` once
  per element, item error, JSON error wins, not-a-list / empty / trailing).

Honest notes:

- JSON over a ~32 MB/s link is still a tie (205 vs dio 206). A probe
  (dart:io client, 11 rounds) put the last byte at ~200-207 ms; decoding
  every chunk as it comes (what dio's FusedTransformer does) finishes at
  the last byte, and so does lucia_net now. Both sit on the transfer
  floor set by the server's pacing, so no client can be 5% faster. (A
  build that read 2 MiB per socket read measured 184 ms, but only
  because the extra CPU kept the cores awake; not kept.)
- Cancel rows belong to the cancelwin agent; they were re-measured here
  because the socket type changed: call fails ×1.13 ahead of http
  (ranges overlap), server sees close a tie (×1.02), no worse than the
  23:00 table (×0.66 and ×0.95 then).
- The 5 MiB download ranges are apart by a little (lucia max 1.58, dio
  min 1.60).

## Cancel rows 75 and 76 (cancelwin, 2026-12-20)

What changed in lucia_net (no public API change):

- `Net._run`: a call with a cancel token returns its own future, and
  `_Call._halt` fails it with the `NetCancelled` first thing in the
  cancel's own turn. The attempt's frames (`_onceJson`, the retry loop)
  unwind afterwards; their result is dropped. Only a cancel does this
  (it is never retried); a timeout still goes through retries.
- `Net._decoded` (get/post/... with decoding) chains with `then` instead
  of `await`, so a failure reaches the caller without being thrown and
  caught once more in that frame.
- `client_io.dart`: the socket is closed in the microtask right after the
  caller's, not before it. Measured on the bench Mac (`tool/cancel_diag*`,
  since removed): the close itself (`Socket.destroy` 10 µs,
  `RawSocket.close` 8 µs, `RawSocket.shutdown` 8 µs) is a message to the
  dart:io I/O thread that costs 8-10 µs on the calling thread, and it was
  13 of the 19 µs from `cancel()` to the caller's catch.

A/B on the work Mac (Flutter 3.50.1), `tool/variants.py 20 cancel`,
min / median / max ms:

| Build | call fails | server sees close |
|---|---|---|
| before (close first) | 0.042 / **0.076** / 0.092 | 0.211 / **0.322** / 0.435 |
| fail the caller first, close first | 0.026 / **0.063** / 0.082 | 0.192 / **0.340** / 0.414 |
| fail first, close one microtask later (kept) | 0.018 / **0.024** / 0.032 | 0.228 / **0.334** / 0.425 |
| http | 0.060 / **0.085** / 0.106 | 0.243 / **0.340** / 0.432 |
| bare dart:io Socket, destroy on cancel (floor) | 0.022 / **0.039** / 0.053 | 0.213 / **0.318** / 0.398 |

Full net bench after the change, work Mac (Flutter 3.50.1), 9 rounds
(`results/net_bench_local_cancelwin.json`), plus the cancel scenario
alone over 20 rounds with the floor contender
(`results/net_bench_local_cancelwin_cancel20.json`):

| Row | lucia_net | http | dio | bare Socket (floor) | verdict |
|---|---|---|---|---|---|
| Cancel → call fails, ms (9 r) | 0.021 / **0.025** / 0.030 | 0.056 / **0.086** / 0.094 | 0.126 / **0.195** / 0.217 | | win ×3.44, ranges apart |
| Cancel → call fails, ms (20 r) | 0.014 / **0.024** / 0.034 | 0.061 / **0.086** / 0.103 | 0.099 / **0.200** / 0.237 | 0.021 / **0.044** / 0.053 | win ×3.58, ranges apart |
| Cancel → server sees close, ms (9 r) | 0.272 / **0.356** / 0.386 | 0.220 / **0.328** / 0.372 | 0.330 / **0.454** / 0.485 | | tie ×0.92, ranges overlap |
| Cancel → server sees close, ms (20 r) | 0.222 / **0.364** / 0.447 | 0.265 / **0.344** / 0.431 | 0.282 / **0.457** / 0.518 | 0.198 / **0.319** / 0.402 | tie ×0.95, ranges overlap |

Every other row of the 9-round table kept its verdict (seq 13,499 vs
http 11,350 req/s; 64 concurrent 27,966 vs dio 22,063; upload, retry,
timeouts, JSON, RSS all wins as before; the slow-link JSON row a tie).

Why row 76 cannot be won with dart:io sockets (the floor): every client,
the bare socket included, closes through the same message to the dart:io
I/O thread, which wakes, closes the fd; the server process's I/O thread
then wakes and posts to its isolate. Lucia already sits on that floor
(bare socket 0.319 vs lucia 0.364 vs http 0.344 in the same 20 rounds,
spread ±0.1 ms). A `RawSynchronousSocket` closed on the calling thread
(no I/O-thread hop) measured 0.188 against 0.237 for the async socket
(bench Mac, 20 rounds): that ~50 µs is the only margin left, and no
public dart:io API closes an async socket's fd on the calling thread
(`ResourceHandle.toFile().closeSync()` would double-close the fd the
I/O thread still owns; an FFI `shutdown()` needs the fd, which dart:io
does not expose). SO_LINGER 0 (reset) was worse (0.418). Closing before
failing the caller buys at most the order of 10 µs on row 76 (inside its
noise) and costs ×3 on row 75, so the caller now goes first.
