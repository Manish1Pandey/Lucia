<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_test-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_test-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">lucia_test</h1>

<p align="center">
  <b>Test helpers for Lucia stores.</b><br>
  One `storeTest` call checks every state a store goes through.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.1-2F6868" alt="version 0.8.1"> <img src="https://img.shields.io/badge/third--party%20dependencies-0-2F6868" alt="0 third-party dependencies"> <img src="https://img.shields.io/badge/tests-59%20passing-2F6868" alt="59 tests passing"> <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

---

**Contents**

- [About](#about)
- [Install](#install)
- [Quick start](#quick-start)
- [What it gives you](#what-it-gives-you)
- [Stores with Persist](#stores-with-persist)
- [Part of Lucia](#part-of-lucia)

## About

- **ONE CALL.** `storeTest(build:, seed:, act:, expect:)` checks a store's states in order.
- **WIDGETS IN ANY STATE.** Pump a widget with its stores already in the state you need.
- **NOW IN FLUTTER_LUCIA.** New tests can import `package:flutter_lucia/testing.dart` instead.
- **OLD TESTS KEEP WORKING.** This package exports the same library.

Test helpers for [Lucia](https://pub.dev/packages/lucia) stores: check the
states a store goes through with one `storeTest` call, and test widgets
with stores in a given state.

The same helpers now come with `flutter_lucia`: a test file can import
`package:flutter_lucia/testing.dart` and the app needs no test package.
This package exports that library, so existing tests keep working.

## Install

Add it as a dev dependency (run the tests with `flutter test`):

```yaml
dev_dependencies:
  flutter_test:
    sdk: flutter
  lucia_test: ^0.8.0
```

It depends only on `lucia`, `flutter_lucia` and `flutter_test` from the
Flutter SDK.

## Quick start

Put this in `test/counter_test.dart`:

```dart
import 'package:lucia/lucia.dart';
import 'package:lucia_test/lucia_test.dart';

class Counter extends Store<int> {
  Counter() : super(0);
  void increment() => set(state + 1);
}

void main() {
  storeTest<Counter>('increment emits the next value',
      build: Counter.new, act: (s) => s.increment(), expect: [1]);
}
```

Run it with `flutter test`. The runnable example is in
[example/main.dart](example/main.dart): `flutter test example/main.dart`.

## What it gives you

- `storeTest(build:, seed:, act:, wait:, skip:, expect:, errors:, verify:)`
- `whenStates(store, [states], interval:)`: put a store into given states
  for widget tests, without running its logic.
- `pumpWithStores`: pump a widget with stores overridden for the test.
- `useMemoryStorage()`: a fresh in-memory `Lucia.storage` for every test
  in the file or group, put back after each test. No longer needed: every
  test already gets one while `Lucia.storage` is not set (below).
- `disposeStoresAfterEachTest()`: after each test in the file or group,
  disposes every store the test made and left undisposed, and resets the
  `StoreRef` instances it made (those made before the test are kept), so
  tests need no `dispose()` lines. `StoreTracker.start()` / `stop()` does
  the same around any block.
- `MemoryStorage` (re-exported from `lucia`): storage kept in memory, for
  tests of stores with `Persist`.
- `RecordingAnalytics` and `RecordingCrashes`: record every analytics and
  crash-reporting call, for checks in tests.

`storeTest` registers a normal `flutter_test` test, so it sits beside
`test()` and `testWidgets()` in the same file and group.

## Stores with `Persist`

No setup is needed, in `storeTest`, `test()` or `testWidgets()`: while
`Lucia.storage` is not set, each test gets its own empty in-memory
storage, so one test's saves never reach the next and no file is
touched. A storage you set yourself is used as is. A new store reads a
saved value back at once, with nothing to wait for:

```dart
import 'package:lucia/lucia.dart';
import 'package:lucia_test/lucia_test.dart';

class ThemeStore extends Store<bool> with Persist<bool> {
  ThemeStore() : super(false);
  @override
  String get persistKey => 'theme';
  @override
  Object? toJson(bool state) => state;
  @override
  bool fromJson(Object? json) => json! as bool;
  void setDark(bool dark) => set(dark);
}

void main() {
  test('the theme survives a restart', () {
    ThemeStore().setDark(true);
    expect(ThemeStore().state, isTrue); // a new store restores it
  });
}
```

## Part of Lucia

`lucia_test` is one package of [Lucia](https://github.com/Manish1Pandey/Lucia),
state management for Flutter with its own routing, networking and gRPC,
and no third-party dependencies.

| Package | What |
|---|---|
| [`lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia) | The core, pure Dart. |
| [`flutter_lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/flutter_lucia) | Widgets for Flutter. Includes `lucia`. |
| [`lucia_router`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_router) | Typed routes, deep links, guards. |
| [`lucia_net`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_net) | HTTP client: typed data, retries, cache, cancel. |
| [`lucia_grpc`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_grpc) | gRPC client with its own HTTP/2, and gRPC-Web. |
| [`lucia_paths`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_paths) | Folders to save files in, on each system. |
| [`lucia_lint`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_lint) | Editor warnings and quick fixes. |
| [`lucia_prime`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_prime) | All of Lucia in one dependency. |
