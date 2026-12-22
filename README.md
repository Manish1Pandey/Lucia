# Lucia

State management for Dart and Flutter, with its own routing, networking
and gRPC. *State* means the data a screen shows.

- **Small to learn.** A value is `0.cell`; a screen that shows it is
  `Watch(...)`. Nothing to generate, no boilerplate.
- **Fast and light.** Half the memory per holder of Provider, the fastest
  derived values we measured, and less added to your app than signals,
  GetX, BLoC, Riverpod, Provider, MobX or Redux.
- **Everything included.** Async loading, undo, persistence, logging,
  analytics, crash reporting, a DevTools tab, a router, an HTTP client and
  a gRPC client, all written for Lucia.
- **No third-party dependencies.** Only the Dart and Flutter SDKs.

New here? Start with [doc/start.md](doc/start.md). It takes about five
minutes.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final count = 0.cell; // a box that holds a number

void main() => runApp(Directionality(
      textDirection: TextDirection.ltr,
      child: GestureDetector(
        onTap: () => count.value++,
        child: Watch((context) => Text('Clicks: ${count.value}')),
      ),
    ));
```

`Watch` draws the text again each time `count` changes, and only that
text.

### First steps: four ideas

1. **A cell holds a value**: `0.cell`, read and set with `.value`.
2. **`Watch` redraws** what reads a cell when that cell changes.
3. **A store** is a class with state and the methods that change it:
   `class Todos extends Store<List<Todo>>`, `set(...)` inside it. Its
   fields are made with `cell(...)` and are cleaned up with the store.
4. **`Scope.watch(Todos.new, (todos) => ...)`** creates a store for one
   screen, redraws like `Watch`, and disposes the store when the screen
   goes away. It follows everything its builder reads, so a screen built
   in it needs no `Watch` inside; add one only to redraw a smaller part.

Tests need nothing from Lucia: plain `test` and `testWidgets` work, and
saved values go to memory in tests.

Optional, when an app needs them (each is one line in a store):
`mutation()` for a button's running/failed/done status,
`persistedCell('key', 0)` for a value that survives a restart,
`textCell()` for a text field's text and controller. Later still:
`Derived`, `AsyncStore`, `own(...)` for other helpers, `storeTest`.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class Todos extends Store<List<String>> {
  Todos() : super(const []);
  late final showDone = cell(true); // disposed with the store
  void add(String title) => set([...state, title]);
}

void main() => runApp(Directionality(
      textDirection: TextDirection.ltr,
      child: Scope.watch(Todos.new, (todos) => GestureDetector(
            onTap: () => todos.add('milk'),
            child: Text('${todos.state.length} todos'),
          )),
    ));
```

## Install

Add `flutter_lucia` to your app's `pubspec.yaml` and run
`flutter pub get` (or run `flutter pub add flutter_lucia`):

```yaml
dependencies:
  flutter_lucia: ^0.8.0
```

It includes the core `lucia` package. To use Lucia straight from this
repository, see the guide's [Install](doc/guide.md#install) section.

## How Lucia compares

Lucia was measured against GetX, BLoC, Riverpod, Provider, MobX, signals
and Redux (and go_router and GetX routing, http and dio, and
package:grpc) on 119 rows: speed, memory, app size, startup, routing,
networking, gRPC, testing and ease of use. Every timing row was run on two
Macs, and the device rows on Android phones and on iOS and Android
simulators.

| Result | Rows |
|---|---|
| Lucia wins | 82 |
| Lucia ties on one phone, loses on another (row 16, list append) | 1 |
| Tie | 32 |
| Lucia loses | 0 |
| Pass/fail checks, all passed | 4 |

A win is counted only when Lucia's slowest run beats the best other
library's fastest. A tie means the ranges overlap. Most ties are floors: an empty
app with no library at all lands in the same range, or the time is spent
in Flutter, the system or the server. A few (list append, rebuild rows,
JS change all, web gzip size) are gaps inside run-to-run noise. A few wins use an opt-in fast
path (`LeanIntCell`), and the scorecard says so on each such row.

Some of the wins (release build, the default API):

| Measure | Lucia | Best other library |
|---|---|---|
| Memory per holder | 48 B | Provider 96 B |
| Create a holder | 12 ns | Provider 19 ns |
| Change one of 10,000 holders | 11 ns | Provider 17 ns |
| Dispose a holder | 10 ns | Provider 17 ns |
| Derived value | 24 ns | state_beacon 50 ns, signals 448 ns |
| Plain update on an Android phone | 22.8 ns | Provider 27.4 ns |
| App size added, Android release | +18.9 KB | signals +25.2 KB |
| Widget rebuilds, router demo | 201 | go_router 212, GetX 216 |
| gRPC client, app size added | 591 KB | package:grpc 919 KB |

For the tightest loops there are also opt-in *lean cells*
(`LeanIntCell`, `LeanCell<T>`, ...) that skip DevTools and logging; see
[packages/lucia](packages/lucia/README.md#lean-cells).

Every row, with its method, numbers and source file, is in
[SCORECARD_DRAFT.md](SCORECARD_DRAFT.md). The programs that produced them
are in [benchmarks/](benchmarks).

## Packages

| Package | What |
|---|---|
| [`lucia`](packages/lucia) | The core. Pure Dart: works in Flutter, on a server, or in a command-line program. Most Flutter apps add `flutter_lucia` instead. |
| [`flutter_lucia`](packages/flutter_lucia) | Widgets for Flutter: `Scope`, `Watch`, `React`, `listenable`, and the test helpers. Includes `lucia`. |
| [`lucia_router`](packages/lucia_router) | Optional. Moves between screens, with typed routes, deep links and guards that check your stores ("signed in?"). |
| [`lucia_net`](packages/lucia_net) | Optional. Talks to web servers: typed data, retries, a cache, cancel. Its own HTTP client, no `http` or `dio`. |
| [`lucia_grpc`](packages/lucia_grpc) | Optional. A gRPC client with its own HTTP/2, and gRPC-Web in the browser. No `package:grpc`. |
| [`lucia_paths`](packages/lucia_paths) | Gives the app a folder to save files in, on each system. |
| [`lucia_test`](packages/lucia_test) | For older tests only: the helpers now come with `flutter_lucia` (`package:flutter_lucia/testing.dart`). |
| [`lucia_lint`](packages/lucia_lint) | Editor warnings and quick fixes for Lucia code. |

## Learn

- [Start](doc/start.md): your first five minutes. Begin here.
- [Guide](doc/guide.md): everything, in order.
- [Cookbook](doc/cookbook.md): log-in, infinite list, forms, offline, search.
- [Routing](doc/routing.md), [Network](doc/network.md),
  [gRPC](packages/lucia_grpc/README.md).
- [Log, analytics, crash reporting](doc/services.md): app-wide, by
  environment, any vendor.
- Moving from [BLoC](doc/migrating-from-bloc.md),
  [GetX](doc/migrate_from_getx.md), [Riverpod](doc/migrate_from_riverpod.md),
  [Provider](doc/migrate_from_provider.md), [MobX](doc/migrate_from_mobx.md)
  or [package:grpc](doc/migrate_from_grpc.md): a mapping table and
  side-by-side code for each.

## Cheat sheet

You do not need to learn all of this. Start with
[doc/start.md](doc/start.md).

| You want | Write |
|---|---|
| One public value | `final count = 0.cell; count.value++;` |
| State + methods | `class X extends Store<T>`; `set(v)` / `update((s) => ...)` inside the store |
| Fields of a store | `late final filter = cell(Filter.all);` (also `mutation()`, `persistedCell(key, v)`, `textCell()`): disposed with the store |
| Rebuild on change | `Watch((context) => ...)`: tracks every store and cell it reads |
| Rebuild on one field | `store.select((s) => s.name)` inside `Watch` |
| Computed value | `Derived(() => a.state.x + b.state.y)` |
| Provide + auto-dispose | `Scope(create: [AuthStore.new, () => CartStore(Scope.read())], child: ...)` |
| Async load | `extends AsyncStore<T>`, `load(api.fetch, retry: ...)`; `state.when(loading:, error:, empty:, data:)` |
| Action status | `Mutation<T>`: idle / loading / data / error |
| Repeat calls | `restartable`, `droppable`, `sequential`, `debounced`, `throttled` |
| Lists, sets, maps | `ListCell`, `SetCell`, `MapCell`; `IntListCell` and `ItemsCell` for the leanest builds |
| Reactions | `effect(() => ...)`, `once(condition, action)`, `React(...)` in the UI |
| Survive restarts | `with Persist<T>` |
| Undo / redo | `with Undo<T>` |
| See every change | `Lucia.observer`, `Lucia.log` (export, time travel), the **lucia** tab in Flutter DevTools |
| App-wide log, analytics, crashes | `Lucia.logger.i(...)`, `Lucia.analytics = ...`, `Lucia.crashes = ...` |
| HTTP | `Net(baseUrl:).get('/me', as: User.fromJson)` |
| Routing | `Screen1<int>('/users/:id', UserPage.new)`, `nav.push<bool>(user(42))`, `guard:` |
| Test | plain `test` / `testWidgets`; optional `storeTest(build:, seed:, act:, expect:)` from `package:flutter_lucia/testing.dart` |

## DevTools

Lucia adds a **lucia** tab to Flutter DevTools, the debugger that comes
with Flutter: every store, its value, each change and what caused it, time
travel and cached queries. There is nothing to install: open DevTools and
enable the extension when it asks.

## Platforms

Lucia is plain Dart and Flutter, so it runs wherever Flutter does. Tested
on Android phones, iOS and Android simulators, Chrome (JavaScript and
WebAssembly), macOS and Linux. The core `lucia` package also runs on the
Dart VM without Flutter.

## Repository layout

| Folder | What |
|---|---|
| `packages/` | The eight packages. Run `flutter pub get` here once to set them all up (a pub workspace). |
| `doc/` | The guides above. |
| `devtools_extension/` | Source of the DevTools tab. It is built into `packages/lucia/extension/devtools`. |
| `benchmarks/` | Every comparison behind the scorecard: core speed (`comparison`, `scale`), app size (`size`), routing (`router`), networking (`net`), gRPC (`grpc`), observability (`observe`), learnability (`learnability`). |
| `e2e/` | Device tests: the kitchen-sink app, startup and memory apps, restart tests. |
| `examples/flowboard/` | A full app built with Lucia: sign-in, a board with drag and undo, search, insights, deep links, offline. |
| `tools/remote/` | Scripts that run tests and benchmarks on a second Mac. Copy `machines.env.example` to `machines.env` first. |
| `SPEC.md` | What Lucia can and cannot do. |
| `SCORECARD_DRAFT.md` | Every comparison row, its numbers and source. |

## Run the tests

```sh
flutter pub get
cd packages/lucia && flutter test && flutter test --platform chrome
```

Each package runs the same way. For the device suites see
`e2e/lucia_kitchen_sink/tool/device_suite.sh` and
`examples/flowboard/app/tool/device_suite.sh`; each benchmark folder has
its own `tool/` scripts.

## Contributing

Issues and pull requests are welcome. Please keep the rules Lucia is built
on:

- no dependency outside the Dart and Flutter SDKs;
- no change to the public API without a major version;
- every change ships with tests, and with a benchmark when it touches
  speed or size.

## License

MIT. See [LICENSE](LICENSE).
