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

Run it with `dart run`. Start with [doc/start.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/start.md); the full
guide is [doc/guide.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/guide.md).

## What is included

Stores and cells, `AsyncStore` and `Mutation`, task helpers (restartable,
droppable, sequential, debounced, throttled), `Derived`, `Effect`, `batch`,
`Family`, `Persist` and `PersistedCell` (one saved value inside a store;
with `FileStorage` from `package:lucia/file_storage.dart`), `Store.own`
(fields disposed with their store), `Undo`, `LuciaObserver`,
`TransitionLog` (export and time travel) and the DevTools panel.

## Timing control

`Timing.debounce` (trailing, `leading`, `maxWait`) and `Timing.throttle`
(`leading`, `trailing`) time any reactive work. `timedReaction` (or
`listenTimed` inside a store) follows a value with them and can `flush`
or `cancel` the waiting run. `runTask` runs async work per key (any value
with `==`, such as `(load, id)`) under a `Concurrency` policy
(restartable by default, droppable, sequential, concurrent), optionally
timed; `flushPending`, `cancelPending` and `isPending` act on the waiting
call. A superseded run is cancelled: it can no longer change state, and
`onRunCancel` lets it abort its request.

```dart
import 'package:lucia/lucia.dart';

abstract interface class SearchRequest {
  Future<List<String>> get result;
  void abort();
}

abstract interface class SearchApi {
  SearchRequest start(String query);
}

class SearchStore extends Store<List<String>> {
  SearchStore(this.api) : super(const []);
  final SearchApi api;

  // 300 ms after typing stops, at least every 2 s while typing goes on.
  // A newer search cancels the running one, which aborts its request.
  Future<void> search(String q) => runTask(search, () async {
    final request = api.start(q);
    onRunCancel(request.abort);
    set(await request.result);
  }, timing: const Timing.debounce(
    Duration(milliseconds: 300),
    maxWait: Duration(seconds: 2),
  ));

  // One lane per item: different items load side by side, and each
  // keeps only its latest load.
  Future<void> addItem(int id) => runTask((addItem, id), () async {
    final rows = await api.start('item:$id').result;
    set([...state, ...rows]);
  });

  // Submit: run the waiting search now instead of after the debounce.
  Future<void> submit() => flushPending(search);
}

void main() {
  final query = Cell('');
  final echo = timedReaction(
    () => query.state,
    (was, now) => print('typed: $was -> $now'),
    timing: const Timing.throttle(Duration(seconds: 1)),
  );
  query.set('l'); // runs at once (leading edge)
  query.set('lu'); // waits for the end of the second
  echo.flush(); // or run it now
  echo.dispose();
}
```

The runnable tour is in [example/main.dart](example/main.dart):
`dart run example/main.dart`.
