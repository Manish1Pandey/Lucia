# lucia

Lucia is state management in pure Dart: plain store classes whose changes
are recorded, with async data and derived values that update themselves.
It works in Flutter apps (through [`flutter_lucia`](https://pub.dev/packages/flutter_lucia)),
on servers and in command-line tools.

## Install

```sh
dart pub add lucia
```

## Quick start

```dart
import 'package:lucia/lucia.dart';

class Counter extends Store<int> {
  Counter() : super(0);
  void increment() => set(state + 1);
}

void main() {
  final counter = Counter()..increment();
  print(counter.state); // 1
}
```

Run it with `dart run`. Start with [doc/start.md](doc/start.md); the full
guide is [doc/guide.md](doc/guide.md).

## What is included

Stores and cells, `AsyncStore` and `Mutation`, task helpers (restartable,
droppable, sequential, debounced, throttled), `Derived`, `Effect`, `batch`,
`Family`, `Persist` and `PersistedCell` (one saved value inside a store;
with `FileStorage` from `package:lucia/file_storage.dart`), `Store.own`
(fields disposed with their store), `Undo`, `LuciaObserver`,
`TransitionLog` (export and time travel) and the DevTools panel.

The runnable tour is in [example/main.dart](example/main.dart):
`dart run example/main.dart`.
