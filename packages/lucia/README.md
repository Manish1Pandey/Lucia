<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/lucia-mask-tricolor-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">lucia</h1>

<p align="center">
  <b>State management in pure Dart.</b><br>
  Stores, async data and derived values, for Flutter, servers and command-line tools.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.4-2F6868" alt="version 0.8.4"> <img src="https://img.shields.io/badge/third--party%20dependencies-0-2F6868" alt="0 third-party dependencies"> <img src="https://img.shields.io/badge/tests-863%20passing-2F6868" alt="863 tests passing"> <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

---

**Contents**

- [About](#about)
- [Install](#install)
- [Quick start](#quick-start)
- [What is included](#what-is-included)
- [Timing control](#timing-control)
- [Int lists](#int-lists)
- [Items cells (smaller web builds)](#items-cells-smaller-web-builds)
- [Lean cells](#lean-cells)
- [Part of Lucia](#part-of-lucia)

## About

- **PURE DART.** Works in Flutter apps (through `flutter_lucia`), on servers and in command-line tools.
- **EVERY CHANGE RECORDED.** Plain store classes; each change is logged with the method that made it.
- **ASYNC AND DERIVED.** Loading, errors and retries built in; derived values update themselves.
- **FAST AND LIGHT.** Half the memory per holder of Provider, and opt-in lean cells for the tightest loops.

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
(fields disposed with their store; `cell(...)`, `mutation()` and
`persistedCell(...)` make and own a field in one step), `Undo`, `LuciaObserver`,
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

## Int lists

`IntListCell` is a `ListCell<int>` (a real `List<int>`, same API and
behaviour) whose `add`, `[]`, `[]=` and `length` are compiled for ints:
appending is the same machine code as a hand-written `List<int>` field.
Use it for long or hot int lists.

```dart
import 'package:lucia/lucia.dart';

void main() {
  final ids = IntListCell([1, 2]);
  ids.addListener(() => print('ids: $ids'));
  ids.add(3); // ids: [1, 2, 3]
  ids[0] = 1; // same value: no notification
}
```

## Items cells (smaller web builds)

`ItemsCell<E>` holds a list in a store but is not itself a `List`. It has
the list changes apps use most (`add`, `addAll`, `insert`, `[]=`,
`remove`, `removeAt`, `removeLast`, `removeWhere`, `clear`, `set`,
`update`) and reads (`length`, `[]`, `first`, `last`, `contains`,
`indexOf`, `forEach`, `toList`), with the same rules as `ListCell`: one
change per call, no notification when nothing changes. `state` is a
read-only copy of the items, made once per change, so widgets that
compare the old and new list see each change.

```dart
import 'package:lucia/lucia.dart';

void main() {
  final todos = ItemsCell<String>();
  todos.addListener(() => print('todos: ${todos.state}'));
  todos.add('milk'); // todos: [milk]
  todos[0] = 'milk'; // same value: no notification
  final count = Derived(() => todos.length);
  print(count.state); // 1
}
```

Why: a compiler that removes unused code (dart2js) has to keep every
`List` member that some `List` call in the program could reach, and a
`ListCell` is a `List`. In a small Flutter web app, using `ItemsCell`
instead of `ListCell` made `main.dart.js` about 3.5 KB smaller. Use
`ListCell` when you need a real `List`, saving, undo or `onChange`.

## Lean cells

`LeanIntCell`, `LeanDoubleCell`, `LeanBoolCell`, `LeanStringCell` and
`LeanCell<T>` are opt-in holders for one value with the smallest object
and change path Lucia has. Reading `value` inside a `Watch`, `React`,
`Derived` or `Effect` subscribes, `select` and `batch` work, setting the
same value does not notify, a throwing listener is reported while the
others still run, and changes after `dispose` are ignored.

```dart
import 'package:lucia/lucia.dart';

void main() {
  final count = LeanIntCell(0);
  final doubled = Derived(() => count.value * 2);
  count.addListener(() => print('count: ${count.value}'));
  count.value++; // count: 1
  count.value = 1; // same value: no notification
  print(doubled.state); // 2

  final ping = LeanIntCell(0, alwaysNotify: true);
  ping.addListener(() => print('ping'));
  ping.value = 0; // ping (notifies on every set)
}
```

A lean cell is not a `Store`: it has no label, no DevTools entry, no
observer, log or breadcrumb reports, no interceptors or action rules, no
time travel, undo or persistence, no custom `equals`, and a `StoreRef`
does not auto-dispose it. In exchange, the `int`, `double`, `bool` and
`String` cells take no type argument and keep the value unboxed: one
32-byte object (a `ChangeNotifier` with one field is 64 bytes), and a
cell with one listener changes on its shortest path (compare, store,
call the listener). Use `Cell` wherever you want the store features.

### Fastest counter: `Cell` or `LeanIntCell`?

For a plain number that a screen shows and a button changes, both are
used the same way: reading `value` in a `Watch` subscribes, and `++`
notifies.

```dart
import 'package:lucia/lucia.dart';

void main() {
  final count = Cell(0); // a Store: DevTools, log, undo, saving
  final fast = LeanIntCell(0); // the smallest, fastest Lucia cell
  final total = Derived(() => count.value + fast.value);
  count.value++;
  fast.value++;
  print(total.state); // 2
}
```

| Pick | When |
|---|---|
| `Cell(0)` | You want the value in DevTools, the log or observer reports, time travel, undo, saving, a `label` or a custom `equals`. |
| `LeanIntCell(0)` | You only read, set, `select`, listen to and dispose it, and want the least cost per change. |

In a release (AOT) build on an Apple M3 Pro, a `LeanIntCell` is faster
than a hand-written `ChangeNotifier` with one `int` field: 2.62 ns vs
4.14 ns to create one, and 3.17 ns vs 3.44 to 3.70 ns per set with one
listener (11 to 15 rounds; rows 9 and 10 of the
[scorecard](https://github.com/Manish1Pandey/Lucia/blob/main/SCORECARD_DRAFT.md)). The default `Cell` costs about 1 ns more per set
than the notifier, because it also checks for an equal value, keeps
the version that `Derived` uses, and reports to DevTools and the log.
Once a widget rebuilds, that 1 ns is lost in the rebuild itself, which
takes tens of microseconds.

With `lucia_lint` installed, the `lucia_prefer_lean_int_cell` hint
points at a `final` local or private `Cell(0)` whose uses are all
members `LeanIntCell` also has, with a quick fix to change it.

The runnable tour is in [example/main.dart](example/main.dart):
`dart run example/main.dart`.

## Part of Lucia

`lucia` is one package of [Lucia](https://github.com/Manish1Pandey/Lucia),
state management for Flutter with its own routing, networking and gRPC,
and no third-party dependencies.

| Package | What |
|---|---|
| [`flutter_lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/flutter_lucia) | Widgets for Flutter. Includes `lucia`. |
| [`lucia_router`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_router) | Typed routes, deep links, guards. |
| [`lucia_net`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_net) | HTTP client: typed data, retries, cache, cancel. |
| [`lucia_grpc`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_grpc) | gRPC client with its own HTTP/2, and gRPC-Web. |
| [`lucia_paths`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_paths) | Folders to save files in, on each system. |
| [`lucia_test`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_test) | Store test helpers (now in `flutter_lucia`). |
| [`lucia_lint`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_lint) | Editor warnings and quick fixes. |
| [`lucia_prime`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_prime) | All of Lucia in one dependency. |
