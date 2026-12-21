# meta_tests_webnames.patch

Apply from the repo root: `patch -p1 < patches/meta_tests_webnames.patch`, then `flutter pub get`.
Made against ~/Desktop/Lucia as of 2026-12-19 02:08, after the speed agent's changes. A dry run on the live tree applies cleanly with no fuzz. `pubspec.lock` is not in the patch because `flutter pub get` writes it again. The `doc/network.md` hunk was dropped: the live tree already has that change.

## 1. Core drops package:meta

- New `lib/src/core/annotations.dart`: `const protected = _Protected();` and `class _Protected { const _Protected(); }`. This is the shape `lucia_lint`'s `isLuciaProtectedAnnotation` looks for: a top-level `protected` declared in a `package:lucia/` library, matched by element.
- New `lib/annotations.dart` exports it. The core (`src/core.dart`) imports it in place of `package:meta`. `pubspec.yaml` now has no `dependencies:`.
- **It is not exported from `lucia.dart`.** I compiled two files in flutter_lucia to check:
  - `import 'package:flutter/foundation.dart'` plus `import 'package:lucia/annotations.dart'`, then `@protected`: error `ambiguous_import` ("defined in package:lucia/src/core/annotations.dart and package:meta/meta.dart (via package:flutter/foundation.dart)"). If `lucia.dart` exported it, every Flutter app with a `@protected` would break.
  - The chosen design: foundation, material, `lucia.dart` and `package:lucia/annotations.dart as lucia`, using `@protected`, `@lucia.protected` and `@meta.protected` side by side. Analyzes clean, and compiled and ran as a test (1/1 passed).
- The other packages (flutter_lucia, lucia_test, lucia_net, lucia_router) have no meta dependency. flutter_lucia's `@visibleForTesting` and lucia_router's `@immutable` come from `package:flutter/foundation.dart`, which is the Flutter SDK. lucia_net was not touched.
- FR-31 test: the analyzer no longer reports Lucia's own `@protected`, so the test now writes an `analysis_options.yaml` that turns on `lucia_lint` by path. It expects `LUCIA_PROTECTED_MEMBER` on the same lines as before (10–13). `dart analyze` runs the plugin offline.
- SPEC.md (FR-31, dependency rows) and CHANGELOG are updated.

## 2. Tests on flutter_test

- `dev_dependencies: flutter_test: sdk: flutter` replaces `test`. All test files import `package:flutter_test/flutter_test.dart`.
- Before: `dart test` gave 301 passed, 22 skipped. After: `flutter test` gives the same 301 passed and 22 skipped before the new tests. With the new tests it is 315 passed, 22 skipped (12 trace-format tests, 1 names guard, 1 FR-75 message test).
- Tests that spawn `dart` (fr31, fr33) use `$FLUTTER_ROOT/bin/dart` and are marked `@TestOn('vm')`.
- So that the rest of their files can run in a browser, the `dart:io` tests moved to their own VM-only files. Their test names are unchanged:
  - FileStorage moved from v02 to `fr26_file_storage_test.dart`.
  - FileSink moved from v05 to `fr46_file_sink_test.dart`.
  - v05's BatchSink test threw `SocketException`; it now throws `StateError` (any error works there).
- `doc/services.md` had a snippet importing `package:test`, which the flutter_lucia docs_test compiles. It now imports flutter_test.

## 3. Method names on the web (naming.dart)

I recorded the real trace formats from Chrome runs and node runs.

| Compiler | Example frame | Notes |
|---|---|---|
| dartdevc (`flutter run -d chrome`, `flutter test --platform chrome`) | `package:app/x.dart 9:5   plus` | Source-mapped, no class name. Lucia frames are skipped by their `package:lucia/` URI; `dart-sdk/` and `package:stack_trace/` zone frames are skipped too. |
| dart2wasm | `at M.Counter.plus (…wasm…)` | Declaring class, plus `inner`, `closure at`, `closure wrapper … trampoline` and `_MixinApplication45&Store&ListMixin&_InPlace` forms. |
| dart2js, not minified | `at Counter.plus$0 (…js…)` | Named after the receiver, so inherited Lucia members show as `Counter.$set$1`. These are skipped using the members the changed store actually inherits. `_callerName` now gets `this`. Handled: `$N` suffixes, `$set$1` escapes, `get$`/`set$` (→ `value=`), constructor bodies, `X_m_closure`, `Object.Type_static`, and anonymous async bodies (a sync start through `_asyncStartSync` is followed; a resumed body gives null). |
| minified release | — | Detected because `_callerName`'s own frame has no name. The result is then always `<unknown>`, never a minified name. |

- Web frames have no `package:` URIs, so Lucia's own frames are skipped by name, using `_luciaNames`. A new VM test, `web_naming_names_test.dart`, checks that set against the sources. I removed `batch` from the set as a check, and the test failed as it should.
- FR-75: when the method is `<unknown>` or `<off>`, the message reads "Lucia: Counter changed state outside an action (…), and the calling method could not be named here (…minified or obfuscated build). Wrap the change in a named action: action('name', () => ...)." A test covers this.
- The `Transition.method` doc lists when names are unavailable.

## Verification (in a private copy)

- `flutter analyze` on packages/lucia reports 1 info: `unawaited_futures` at test/notify_path_test.dart:332. It is in the base too, from the other agent's file, and I left it.
- **VM:** lucia 315 passed, 22 skipped, 0 failed. lucia_test 31/31, lucia_router 50/50, lucia_lint 23/23.
- **flutter_lucia and lucia_net:** they have the same failures as the unchanged base, so nothing new:
  - flutter_lucia `docs_test`: the `lucia_test/README.md:59` snippet (`useMemoryStorage`, …) fails.
  - lucia_net: `http_transport_test` "cancel aborts…" and "timeout on a real connection" fail.
- **Chrome (dartdevc), `flutter test --platform chrome`:** 301 passed, 22 skipped. Every method-name test passes (store_test, async_test, web_naming_test, v07, v08: 83/83).
  - Two non-name failures: v08_adversarial "ListCell out-of-range indices (fast path / reporting)". On the web, `ListCell.removeAt(3)` throws IndexError because it reads `_value[index]` first, while a plain JS list throws RangeError (collections.dart:349). This is a real web bug in core, and I did not touch it.
- **Chrome (dart2wasm), `--wasm`:** 301 passed, 22 skipped. All method-name tests pass.
  - Two non-name failures: v08_adversarial "ListCell setRange(1, 3, self)": got [1, 1, 1], expected [1, 1, 2]. Another web bug in core collections.
- **dart2js:** a probe app (compiled with `dart compile js`, run in node) gives `[plus, value=, <unknown>, task, refresh, addItem, <unknown>]` at -O0, -O2 and -O4 without minifying. The VM gives `[plus, value=, later, task, refresh, addItem, <unknown>]`. At -O4 minified, every entry is `<unknown>` and the FR-75 message asks for `action('name', ...)`.

## Limits

- In JS builds (dartdevc, dart2js), a change made after an `await` inside the store's own async method has no name: the async body runs as an anonymous function with no caller frames, so `later` above is `<unknown>`. Tasks and `AsyncStore.load` still give the name, because they capture it before the await. dart2wasm gets it (`Counter.later inner`).
  - The store_test case "method name survives an await" is therefore `testOn: '!js'`. Flutter's wasm runner also counts as js, so in practice it runs on the VM only.
- dart2js inlines small methods, so a store method inlined into a widget callback has no frame left to read.
- Firefox and Safari trace formats (`name@url`) are not parsed; only V8 (Chrome, Edge) is.
