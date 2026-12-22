<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# lucia_grpc against package:grpc 5.2.1

Method: `tool/run.py`, 15 interleaved rounds, a fresh AOT process per client per
round, one package:grpc server (`bin/server.dart`, 4 isolates) for both clients.
Values are min / median / max over the 15 rounds. Both clients run in the same run
on the same machine.

## Work Mac (Flutter 3.50.1), `results/grpc_bench_local3.json`, 2026-12-20 ~06:00

Machine load was high during this run (load average about 10).

| Row | lucia_grpc | package:grpc | Verdict |
|---|---:|---:|---|
| Unary sequential p50 (µs) | 136 / 140 / 141 | 209 / 212 / 217 | Win |
| Unary sequential p99 (µs) | 309 / 417 / 434 | 442 / 563 / 610 | Win (ranges apart by 8 µs) |
| Unary sequential req/s | 6,145 / 6,288 / 6,823 | 3,942 / 4,181 / 4,440 | Win |
| Unary 64 concurrent, one channel, req/s | 11,007 / 11,330 / 12,254 | 8,217 / 8,364 / 9,068 | Win |
| Server stream msgs/s (10,000 x 1 KiB) | 71,341 / 75,606 / 80,638 | 432 / 441 / 476 | Win (about 170x) |
| Server stream MB/s | 73.1 / 77.4 / 82.6 | 0.44 / 0.45 / 0.49 | Win |
| Bidi ping-pong p50 (µs) | 87 / 89 / 90 | 115 / 117 / 123 | Win |
| Bidi ping-pong p99 (µs) | 143 / 250 / 281 | 216 / 324 / 366 | Ranges overlap (median better) |
| 10 MB unary round trip (ms) | 34.2 / 38.7 / 46.5 | 49.7 / 53.6 / 61.9 | Win |
| Cancel until the call fails (µs) | 18 / 26 / 36 | 139 / 204 / 334 | Win |
| Cancel until the server sees RST_STREAM (µs) | 287 / 359 / 403 | 218 / 315 / 461 | Tie (server-side floor) |
| 100 ms deadline fires late by (µs) | 325 / 524 / 915 | 2,724 / 3,150 / 3,774 | Win |
| Peak RSS growth, 10 x 10 MB unary (MB) | 48.8 / 50.8 / 58.2 | 41.6 / 49.7 / 51.7 | Loss (overlap, median 1.1 MB higher) |

Size (`results/size_local3.json`, bytes added to the same app without a gRPC client):

| Row | lucia_grpc | package:grpc | Verdict |
|---|---:|---:|---|
| AOT executable | 574,560 | 919,296 | Win (-37%) |
| dart2js -O4, plain Dart web app, raw | 119,873 | 121,286 | Win (-1.2%) |
| dart2js -O4, plain Dart web app, gzip -9 | 39,092 | 37,603 | Loss (+1,489 B) |
| dart2js -O4, in a Lucia app, raw | 77,503 | 108,612 | Win (-29%) |
| dart2js -O4, in a Lucia app, gzip -9 | 24,229 | 33,374 | Win (-27%) |

## Bench Mac (Flutter 3.50.3), confirmation run, 2026-12-20 ~06:50

`~/Desktop/Lucia/tools/remote/results/20261220-065139_lucia-grpc-comparison_87101`, same
method, both clients in the same run.

| Row | lucia_grpc | package:grpc | Verdict |
|---|---:|---:|---|
| Unary sequential p50 (µs) | 74 / 75 / 76 | 97 / 98 / 99 | Win |
| Unary sequential p99 (µs) | 119 / 124 / 136 | 146 / 150 / 152 | Win |
| Unary sequential req/s | 12,544 / 12,802 / 12,984 | 9,870 / 9,943 / 10,044 | Win |
| Unary 64 concurrent req/s | 27,981 / 29,783 / 30,355 | 24,020 / 26,676 / 27,256 | Win |
| Server stream msgs/s | 171,350 / 187,846 / 206,309 | 1,463 / 1,507 / 1,547 | Win |
| Server stream MB/s | 175 / 192 / 211 | 1.50 / 1.54 / 1.58 | Win |
| Ping-pong p50 (µs) | 43 / 43 / 43 | 50 / 50 / 51 | Win |
| Ping-pong p99 (µs) | 73 / 79 / 89 | 74 / 83 / 98 | Overlap |
| 10 MB round trip (ms) | 23.3 / 23.7 / 24.5 | 31.2 / 31.8 / 32.1 | Win |
| Cancel until the call fails (µs) | 14 / 16 / 21 | 66 / 70 / 76 | Win |
| Cancel until the server sees RST_STREAM (µs) | 127 / 134 / 141 | 123 / 128 / 153 | Tie |
| 100 ms deadline late by (µs) | 108 / 220 / 508 | 2,705 / 3,315 / 3,659 | Win |
| Peak RSS growth, 10 x 10 MB (MB) | 51.3 / 53.7 / 58.5 | 48.2 / 48.7 / 50.1 | Loss |

Size: identical bytes to the work Mac.

## Ergonomics (`ergo/`, `ergo/lines.json`)

The same screen (a unary greeting call with loading, error and data states, plus a
server stream of updates):

| Rival | Lines |
|---|---:|
| Lucia (`GrpcCell` + `GrpcStreamCell`, includes a 15-line hand-written client class) | 40 |
| package:grpc + Riverpod | 44 |
| package:grpc + flutter_bloc | 62 |

## Why the rows that are not wins stay that way

- **Cancel until the server sees RST_STREAM.** lucia_grpc writes RST_STREAM within
  microseconds. It goes through microtasks and a RawSocket write, as the "call fails" row
  shows (26 µs). What remains is the package:grpc server noticing the reset: its event
  loop, http2 parsing and the stream's onCancel. Both clients sit on the same floor.
- **Ping-pong p99.** The medians are 23% apart, but the tails overlap at this machine load
  (one or two OS scheduling stalls per 10,000 round trips). The tails also overlap on the
  bench Mac (73-89 vs 74-98 µs), so this row is not won.
- **Peak RSS, 10 MB messages.** A receive-only run is equal or better (lucia 46.7-48.3 MB,
  grpc 48.7-51.0 MB, `tool/_diag/mem_diag.dart recv`). The extra appears only when
  lucia also sends 10 MB (echo). Two changes were tried:
  - Handing the socket (list, offset) ranges instead of views: no change.
  - A 64 KB socket read cap instead of 256 KB (256 KB reads land in old space): echo went
    from 51.9-58.1 MB to 50.5-52.8 MB, against grpc's 49.1-49.8 MB. This one is kept.

  - Dropping the unary request once the call commits, so it is not live while the 10 MB
    answer arrives: echo went to 51.6-51.8 MB, against grpc's 48.4-50.7 MB. This one is
    kept.

  About 3 MB remains, and it is a clear loss on the bench Mac. No copy was found on the
  send path (the same `writeToBuffer` encoder, prefix and payload sent separately,
  RawSocket writes straight from the list).
  - Cause found (2026-12-20, grpcmem, `--verbose_gc` traces): (1) socket reads are external
    malloc memory freed only at a scavenge, and the VM scavenges at 4x new-space capacity.
    Per-frame allocations while sending 10 MB raised that capacity, so up to 8 MB of read
    buffers piled up (grpc: about 1.8 MB, its own allocations scavenge sooner). The send path
    now allocates nothing per frame: the pile is 2-4 MB. (2) lucia allocates one 10 MB buffer
    less per call than grpc (no framing copy), so the first call does not cross the 34 MB
    old-space soft threshold until the answer is decoded. The dead request and receive buffer
    are still resident when the next request is encoded, and when the concurrent mark has not
    finished by then, the peak is about 7 MB higher. That is VM GC timing. A library cannot
    change it without allocating garbage.
  - After (bench Mac, `results/20261220-143912_lucia-grpc-comparison_40390`, load high at the
    start): lucia 49.0 / 50.1 / 57.9 MB, grpc 52.6 / 53.5 / 57.7 MB. Median and min win, the
    ranges overlap (one GC-race outlier each). Work Mac (`results/grpc_bench_local4.json`):
    46.8 / 49.9 / 56.8 against 49.9 / 53.8 / 55.6. Other rows unchanged or better.
- **JS gzip in a plain Dart web app.** lucia_grpc's channel state is a Lucia `Cell`.
  Creating any Lucia store links Lucia core's DevTools and caller-name code (dart2js
  dump-info: `_callerNameIn`, `_registerExtensions`, `TransitionLog`, `Logger`, about 16 KB
  raw of core.dart). That code belongs to Lucia core, not to lucia_grpc. In a Lucia app,
  where core is already present, lucia_grpc adds 27% less gzip than package:grpc.

## Browser limits (gRPC-Web, both libraries)

Browsers' fetch and XHR cannot stream a request body to a gRPC-Web proxy. So client
streaming and bidi streaming are not available in the browser for lucia_grpc or for
package:grpc. Unary and server streaming are supported.
