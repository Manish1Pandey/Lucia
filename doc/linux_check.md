<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Linux check</h1>

<p align="center"><b>Test and build results on a Linux machine.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Internal-5A6270?style=flat" alt="Internal"> <img src="https://img.shields.io/badge/read-5%20min-1C3C3C" alt="5 min read"></p>

---

**Contents**

- [Machine](#machine)
- [Package tests (VM)](#package-tests-vm)
- [Linux desktop app](#linux-desktop-app)
- [Linux-specific findings](#linux-specific-findings)

Every number on this page: **Kali laptop, Flutter 3.50.1, 4 cores**.
Checked 2026-12-20. These are test and build results only. No benchmark from
this machine goes into the scorecard.

## Machine

- Kali Linux, kernel 6.19.14, x86_64, 4 cores, 3.8 GB RAM (about 3 GB free)
- Flutter 3.50.1, Dart 3.14.0
- Workspace copied with rsync (without `build/` and `.dart_tool/`), then `flutter pub get` at the workspace root

## Package tests (VM)

All runs used `flutter test -j 2 --timeout 120s`, one package at a time.

| Package | Passed | Failed | Skipped | Time | Result |
|---|---|---|---|---|---|
| lucia | 735 (+2 on re-run) | 0 after re-run | 0 | 408 s | Pass |
| flutter_lucia | 195 | 0 | 0 | 90 s | Pass |
| lucia_test | 59 | 0 | 0 | 23 s | Pass |
| lucia_net | 234 | 0 | 0 | 67 s | Pass |
| lucia_net in headless Chromium (`--platform chrome`) | 92 | 0 | 0 | 142 s | Pass |
| lucia_router | 139 | 0 | 1 (a web-only test, skipped by design) | 33 s | Pass |
| lucia_paths | 34 | 0 | 0 | 15 s | Pass |
| lucia_grpc (still being written) | 262 | 1 | 0 | 52 s | 1 failure, listed below |

Two lucia tests failed the first time because the machine was overloaded.
Each one passed when run again by itself:

- `test/fr33_devtools_test.dart`: `setUpAll` timed out after 120 s while it waited for a child `dart --enable-vm-service` process to start, with two test files running at once. Run alone: 9 of 9 pass in 15 s.
- `test/fr31_protected_test.dart`: hit its own 5-minute timeout. It runs a real `dart analyze` with the lucia_lint plugin, and that took too long with another test file running at the same time. Run alone: passes in 127 s.

## Linux desktop app

Linux desktop was turned on with `flutter config --enable-linux-desktop`. The
workspace has no Linux runner and no `integration_test/` folder. So two example
apps were copied to a scratch folder outside the workspace (`~/lucia-linux/scratch`
on the laptop), and `flutter create --platforms=linux .` was run in each copy.
Each copy got a small integration test. Nothing in the workspace was changed.

| App | Source | Release build | Bundle | libapp.so | Integration test (`xvfb-run -a flutter test integration_test -d linux`) |
|---|---|---|---|---|---|
| shop | `packages/lucia_router/example/lib/main.dart` | OK, 60 s | 23 MB | 4,506,584 bytes | 1/1 pass: sign-in guard, tabs, typed `Screen1<int>`, sheet with a result, screen-owned `Basket` store, snack, sign-out guard |
| counter | `packages/flutter_lucia/example/main.dart` | OK, 22 s | 20 MB | 2,081,752 bytes | 1/1 pass: `Store` + `Watch` rebuild on tap, `AsyncStore` goes from loading to data |

The runner executable is 23,296 bytes in both apps. The tests ran on a virtual
display (Xvfb), so no window opened on the laptop's desktop.
`usePathUrlStrategy()` in the router example does nothing on Linux, as expected.

## Linux-specific findings

- **Lucia libraries: none.** No path-separator, file-watching, socket or timing bug showed up in lucia, flutter_lucia, lucia_test, lucia_net, lucia_router or lucia_paths.
- **lucia_grpc (not chased; other work owns this package and it is still changing):** `test/adversarial/h2_hostile_test.dart` › "misbehaving streams PING flood while not reading: client memory stays bounded" fails. The hostile server keeps writing PING bursts after the client has reset the connection. `H2Peer.send` (`test/adversarial/support/hostile_server.dart:217`) already wraps `socket.add` in a try/catch, but the `dart:io` failure (`socket_patch.dart:2604` assertion) comes back later, asynchronously, through the socket's done future. So the try/catch never sees it, and the test reports it as an uncaught error. The test then expects GOAWAY code `11` (ENHANCE_YOUR_CALM) and gets `null` (`h2_hostile_test.dart:536`). The server never recorded a GOAWAY, because the connection broke first. Linux socket buffers fill and reset differently from macOS, so the client's flood check (`connection.dart:722`) loses the race against the TCP reset. Proposed fix: (1) in the test support, attach `socket.done.catchError((_) {})` once when `H2Peer` is created, so the late write error is not left unhandled; (2) in the test, accept either GOAWAY ENHANCE_YOUR_CALM or a clean failure with `StatusCode.resourceExhausted` or unavailable when the transport is reset first. The test's goal, a bounded client and a clean failure within 7 s, still holds. The workspace copy changed after this run (`lib/src/web/*`), so re-check on the current code before acting.
- **Test speed on small machines (not a bug):** `fr33_devtools_test` and `fr31_protected_test` start child Dart processes and need about 15 s and 127 s when run alone. Under `-j 2` on 4 cores they time out. If these suites should pass under full concurrency on small Linux CI boxes, give `fr33_devtools_test`'s `setUpAll` wait a longer timeout, or tag both tests so they run alone.

---

**Where next:** [How Lucia is developed](process.md) · [Start](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
