# flutter_lucia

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
        child: Scope(
          create: [Counter.new],
          child: Watch((c) => Text('Count: ${c.of<Counter>().state}')),
        ),
      ),
    );
```

Start with [doc/start.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/start.md) for a step-by-step first app. The
full guide is [doc/guide.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/guide.md).

Saved state (`Persist`, `PersistedCell`) needs no setup: Lucia opens a
file in the app's own folder (`localStorage` on the web) when the first
saved value is read, and memory in tests. To choose another storage, set
`Lucia.storage = await openStorage(...);` at the top of `main`. `FileStorage` and `FileSink`
are exported too (a web stand-in keeps web builds compiling).

## Tests

The test helpers come with this package: test files import
`package:flutter_lucia/testing.dart` (`storeTest`, `pumpWithStores`, fake time, async matchers, tester steps, and all of
`flutter_test`). No test package to add; app code never imports it, so
release builds do not grow.

Hidden screens (`TickerMode` off, such as a route under another) skip
rebuilds and catch up once when shown.

A complete app with a counter and an async store is in
[example/main.dart](example/main.dart).
