# net_speed.patch: lucia_net request speed

Built on the live tree after web_traces_retry_when.patch. Files: `packages/lucia_net/lib/src/net.dart` and a new `packages/lucia_net/test/net_timer_test.dart` (7 tests).
Apply it with `cd ~/Desktop/Lucia && patch -p1 < patches/net_speed.patch`.

## The main cause
Setting or stopping the earliest Dart `Timer` sends a message to the VM event handler. Each one costs about 8 us on this Mac, and more counting the event-handler thread.
Before this patch, every sequential call created its timeout timer and then cancelled it, because the active set went empty after each call. Net overhead with an instant transport was 25 us per call. 22 us of that was the timer.

## Changes (no API or behaviour change)
1. **Shared timeout timer reused between back-to-back calls.** When the last call ends, the timer is stopped up to 32 microtask hops later, still inside the same microtask run. That is not a Timer. A call that starts right after keeps using the same timer.
   - No timer is left pending: `FakeAsync.flushMicrotasks` and the end of the event-loop turn both stop it.
   - `no_pending_timer_test` passes.
   - `Net.close` still stops the timer at once.
   - Each call still times out at its own deadline (tested).
2. The charset lookup in `NetResponse._encoding` caches the last content-type, so the RegExp no longer runs on every response.
3. `AuthInterceptor` copies the request with the header map already lower case. It no longer lower-cases the whole map a second time, and it lower-cases the header name only once.
4. `onResponse` interceptors run synchronously when they are synchronous, like `onRequest` already did.
5. `_Call.start` is no longer `async`.
6. `readAll` uses one Completer instead of three futures (forEach, then, race). The cancel/timeout race and forEach's error behaviour are kept.
7. Elapsed time is read from the call's start time instead of a separate Stopwatch.

Net overhead per call with an instant transport: **25 us before, 3 us after.**

## Verification (rebased copy)
- VM tests: 82 pass (were 79).
- Chrome tests: 75 pass (were 72).
- `flutter analyze`: clean.
- `dart format`: clean.
- flutter_lucia tests: 98 pass.
- Dry-run on the live tree: clean.

## Results (AOT, Mac load average 16 to 25, 5 interleaved repetitions, medians)

Server in its own process; CPU is client user+sys time per request:

| scenario | raw HttpClient | lucia_net after | before | http | dio |
|---|---|---|---|---|---|
| seq rps | 4793 | 4737 | 4073 | 4356 | 3323 |
| seq CPU us/req | 139 | 144 | 174 | 176 | 256 |
| seq rps, another earlier timer present | 5135 | 4757 | 4801 | 4776 | 4122 |
| par16 rps | 11346 | 11122 | 10656 | 10706 | 8829 |
| par16 CPU us/req | 107 | 110 | 111 | 115 | 137 |

Coordinator drivers, server isolate in the same process:
- seq.dart, lucia/http seq ratio: before 1.01 / 1.04 / 0.98, after 1.14 / 1.13 / 1.19. Par about 1.0.
- all.dart, lucia/http seq ratio: before 1.03 / 1.05 / 0.95, after 1.06 / 1.02 / 1.04. Download stays about 3 ms vs http about 5 ms.

## Limits
- **Parallel:** every client hits the same server limit (one server isolate). A minimal raw-socket prototype client did not move parallel rps either. No client-side change can give a clear parallel win.
- **Sequential:** the floor is raw `HttpClient`, which http also uses. A raw-socket prototype was only about 7% faster than `HttpClient`.
  - The lead over http comes from not touching timers. In a process that already has an earlier timer, the timer saving disappears: dio's 3 s idle-connection timers in all.dart do this. lucia is then level with http (about 1 to 5%) and about 4 to 7% under raw. The rest is roughly 3 us in Net plus 3 us in the transport.
