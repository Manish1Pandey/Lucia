<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_test-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_test-light.png" alt="Lucia" width="160">
  </picture>
</p>

## Unreleased

- README: the "Part of Lucia" table lists `lucia_prime`, the one-dependency option.

## 0.8.1

- The logo in the README shows on pub.dev.

## 0.8.0

First public release. Versions 0.1 to 0.7 were internal; their features are
listed below.

New in 0.8:

- The helpers moved to `flutter_lucia` (`package:flutter_lucia/testing.dart`);
  this package exports that library, so imports of
  `package:lucia_test/lucia_test.dart` keep working.
- `storeTest` gives each test a fresh `MemoryStorage` when `Lucia.storage`
  is not set, so stores with `Persist` need no setup; it is removed after
  the test.
- `useMemoryStorage()`: a fresh in-memory `Lucia.storage` per test for
  plain `test()` and `testWidgets()`.
- `whenStates` works on persisted stores without storage, and saved data
  no longer overwrites the states it sets.
- Re-exports `MemoryStorage` and `LuciaStorage` from `lucia`.

Earlier:

- `storeTest(build:, seed:, act:, wait:, skip:, expect:, errors:, verify:)`:
  checks the states a store emits, without widgets.
- `whenStates(store, [states], interval:)`: puts a store into given states
  for widget tests, without running its logic.
- Built on `flutter_test` from the Flutter SDK: the only dependencies are
  `lucia` and the SDK. Run its helpers with `flutter test`.
- Works with the 0.8 collection stores (`ListCell`, `SetCell`, `MapCell`)
  and `AsyncCell`.
