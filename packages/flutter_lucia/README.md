<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/flutter_lucia-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/flutter_lucia-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">flutter_lucia</h1>

<p align="center">
  <b>Flutter widgets for Lucia.</b><br>
  Provide stores, rebuild only what changed. One import for everything.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.1-2F6868" alt="version 0.8.1"> <img src="https://img.shields.io/badge/third--party%20dependencies-0-2F6868" alt="0 third-party dependencies"> <img src="https://img.shields.io/badge/tests-216%20passing-2F6868" alt="216 tests passing"> <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

---

**Contents**

- [About](#about)
- [Install](#install)
- [Quick start](#quick-start)
- [Fast path: WatchText (opt-in)](#fast-path-watchtext-opt-in)
- [Tests](#tests)
- [Part of Lucia](#part-of-lucia)

## About

- **ONE IMPORT.** Re-exports `package:lucia/lucia.dart`: stores, async, `Derived`, `Persist` and the rest.
- **SCOPE.** Provides stores to a screen and disposes them when the screen goes away.
- **WATCH.** Rebuilds only the widgets that read a store that changed.
- **TESTS INCLUDED.** `package:flutter_lucia/testing.dart`: no extra test package needed.

Flutter widgets for [Lucia](https://pub.dev/packages/lucia) state management:
`Scope` provides and disposes stores, and `Watch` rebuilds only the parts
that read a store that changed.

It re-exports `package:lucia/lucia.dart`, so one import covers stores,
async, `Derived`, `Persist` and the rest. `React` runs side effects,
`store.listenable` plugs into any Flutter widget, and `TextCell` holds the
text and focus of one text field.

## Install

```sh
flutter pub add flutter_lucia
```

## Quick start

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class Counter extends Store<int> {
  Counter() : super(0);
  void increment() => set(state + 1);
}

void main() => runApp(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Scope.watch(
          Counter.new,
          (counter) => Text('Count: ${counter.state}'),
        ),
      ),
    );
```

The first steps need four ideas: a cell (`0.cell`, `.value`), `Watch`, a
`Store` (`set`, fields made with `cell(...)`), and `Scope.watch` (one
store per screen, disposed with it; it follows every read in its builder,
so a screen built in it needs no `Watch` inside). Plain `test` and `testWidgets` test
them. Everything else is optional until an app needs it: `mutation()`,
`persistedCell(...)` and `textCell()` fields (each disposed with its
store, like `cell`), `Scope(create: [...])` with `context.of` for stores
shared by many screens, `Derived`, `AsyncStore`, `own(...)` and
`storeTest`.

Start with [doc/start.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/start.md) for a step-by-step first app. The
full guide is [doc/guide.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/guide.md).

Saved state (`Persist`, `PersistedCell`) needs no setup: Lucia opens a
file in the app's own folder (`localStorage` on the web) when the first
saved value is read, and memory in tests. To choose another storage, set
`Lucia.storage = await openStorage(...);` at the top of `main`. `FileStorage` and `FileSink`
are exported too (a web stand-in keeps web builds compiling).

## Fast path: `WatchText` (opt-in)

`WatchText` shows a string like `Text` and follows the stores it reads,
but a change puts the new string straight into the text's render object:
no widget rebuilds. Use it for a counter, a total or a status line that
changes often; keep `Watch` when the widget itself depends on a store.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final count = 0.cell;
final cart = ListCell<String>();

Widget counter() => WatchText(() => 'Count: ${count.value}');

Widget cartSize() => WatchText(
  () => '${cart.length} items',
  style: const TextStyle(fontSize: 20),
);
```

It takes `Text`'s parameters and keeps `DefaultTextStyle`, bold text and
text scaling from `MediaQuery`, `SelectionArea` and semantics (the shown
string is the label). An app that does not use it does not grow.

## Tests

The test helpers come with this package: test files import
`package:flutter_lucia/testing.dart` (`storeTest`, `pumpWithStores`, fake time, async matchers, tester steps, and all of
`flutter_test`). No test package to add; app code never imports it, so
release builds do not grow.

Hidden screens (`TickerMode` off, such as a route under another) skip
rebuilds and catch up once when shown.

A complete app with a counter and an async store is in
[example/main.dart](example/main.dart).

## Part of Lucia

`flutter_lucia` is one package of [Lucia](https://github.com/Manish1Pandey/Lucia),
state management for Flutter with its own routing, networking and gRPC,
and no third-party dependencies.

| Package | What |
|---|---|
| [`lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia) | The core, pure Dart. |
| [`lucia_router`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_router) | Typed routes, deep links, guards. |
| [`lucia_net`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_net) | HTTP client: typed data, retries, cache, cancel. |
| [`lucia_grpc`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_grpc) | gRPC client with its own HTTP/2, and gRPC-Web. |
| [`lucia_paths`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_paths) | Folders to save files in, on each system. |
| [`lucia_test`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_test) | Store test helpers (now in `flutter_lucia`). |
| [`lucia_lint`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_lint) | Editor warnings and quick fixes. |
| [`lucia_prime`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_prime) | All of Lucia in one dependency. |
