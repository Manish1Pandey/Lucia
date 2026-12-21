# lucia_test

Test helpers for [Lucia](https://pub.dev/packages/lucia) stores: check the
states a store goes through with one `storeTest` call, and test widgets
with stores in a given state.

The same helpers now come with `flutter_lucia`: a test file can import
`package:flutter_lucia/testing.dart` and the app needs no test package.
This package exports that library, so existing tests keep working.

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
