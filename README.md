<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="doc/assets/lucia-mask-tricolor-dark.png">
    <img src="doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="300">
  </picture>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="doc/assets/lucia-wordmark-dark.svg">
    <img src="doc/assets/lucia-wordmark-light.svg" alt="Lucia: state, routing, network, gRPC" width="300">
  </picture>
</p>

<p align="center">
  <b>State management for Flutter that is small to learn, fast and complete.</b><br>
  Routing, networking and gRPC included. Zero third-party dependencies.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.2-2F6868" alt="version 0.8.2">
  <img src="https://img.shields.io/badge/dependencies-0-2F6868" alt="0 dependencies">
  <img src="https://img.shields.io/badge/scorecard-87%20wins%20%C2%B7%200%20losses-D3F36B?labelColor=1C3C3C" alt="87 wins, 0 losses">
  <img src="https://img.shields.io/badge/tests-2%2C026%20passing-2F6868" alt="2,026 tests passing">
  <img src="https://img.shields.io/badge/Dart-3.8%2B-2F6868" alt="Dart 3.8+">
  <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Android-1C3C3C?style=for-the-badge" alt="Android">
  <img src="https://img.shields.io/badge/iOS-1C3C3C?style=for-the-badge" alt="iOS">
  <img src="https://img.shields.io/badge/Web%20(JS%20%2B%20Wasm)-1C3C3C?style=for-the-badge" alt="Web">
  <img src="https://img.shields.io/badge/macOS-1C3C3C?style=for-the-badge" alt="macOS">
  <img src="https://img.shields.io/badge/Linux-1C3C3C?style=for-the-badge" alt="Linux">
  <img src="https://img.shields.io/badge/Dart%20VM-1C3C3C?style=for-the-badge" alt="Dart VM">
</p>

---

**Contents**

- [About Lucia](#about-lucia)
- [Install](#install)
- [Counter app in 3 steps](#counter-app-in-3-steps)
- [Four ideas](#four-ideas)
- [The pillars](#the-pillars)
  - [State](#state)
  - [Routing](#routing)
  - [Network and gRPC](#network-and-grpc)
  - [Log, analytics, crash reporting](#log-analytics-crash-reporting)
- [How Lucia compares](#how-lucia-compares)
- [Packages](#packages) · [Learn](#learn) · [Cheat sheet](#cheat-sheet)
- [DevTools](#devtools) · [Platforms](#platforms)
- [Repository layout](#repository-layout) · [Run the tests](#run-the-tests)
- [Contributing](#contributing) · [License](#license)

## About Lucia

*State* means the data a screen shows. Lucia keeps it, and redraws only
the parts of the screen that use it when it changes.

- **SMALL TO LEARN.** A value is `0.cell`; a screen that shows it is
  `Watch(...)`. No code generation, no boilerplate.
- **FAST AND LIGHT.** Half the memory per holder of Provider, the fastest
  derived values we measured, and less added to your app than signals,
  GetX, BLoC, Riverpod, Provider, MobX or Redux.
- **EVERYTHING INCLUDED.** Async loading, undo, persistence, logging,
  analytics, crash reporting, a DevTools tab, a router, an HTTP client and
  a gRPC client, all written for Lucia.
- **NO THIRD-PARTY DEPENDENCIES.** Only the Dart and Flutter SDKs.

> **New here?** [doc/start.md](doc/start.md) takes about five minutes.
>
> **Coming from GetX, BLoC, Riverpod, Provider or MobX?** Each has a
> side-by-side guide in [Learn](#learn).

## Install

Add `flutter_lucia` to your app's `pubspec.yaml` and run
`flutter pub get` (or run `flutter pub add flutter_lucia`):

```yaml
dependencies:
  flutter_lucia: ^0.8.0
```

It includes the core `lucia` package. To use Lucia straight from this
repository, see the guide's [Install](doc/guide.md#install) section.

## Counter app in 3 steps

The Flutter counter, with Lucia.

**Step 1.** Add `flutter_lucia` (see [Install](#install)).

**Step 2.** Make a value the app can watch:

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

final count = 0.cell; // a box that holds a number
```

**Step 3.** Show it with `Watch`, change it with `count.value++`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final count = 0.cell;

void main() => runApp(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Watch((context) => Text('Clicks: ${count.value}')),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => count.value++,
          child: const Icon(Icons.add),
        ),
      ),
    ));
```

That is the whole app. `Watch` redraws the text each time `count`
changes, and only that text. No controller class, no binding, no code
generation, nothing to dispose.

## Four ideas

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

## The pillars

### State

A store keeps the state and the methods that change it. Optional helpers
are one line each: `mutation()` for a button's running/failed/done
status, `persistedCell('key', 0)` for a value that survives a restart,
`textCell()` for a text field. Later still: `Derived`, `AsyncStore`,
`storeTest`.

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

**More:** [Guide](doc/guide.md) · [Cookbook](doc/cookbook.md)

### Routing

`lucia_router`: typed routes, deep links, and guards that check your
stores ("signed in?"). No `context` needed to move between screens.

```dart
import 'package:flutter/widgets.dart';
import 'package:lucia_router/lucia_router.dart';

final home = Screen('/', () => const Text('Home'));
final user = Screen1<int>('/users/:id', (id) => Text('User $id'));

final nav = Nav(screens: [home, user]);

void openUser() {
  nav.push(user(42)); // goes to /users/42, typed
}

void main() => runApp(
  WidgetsApp.router(color: const Color(0xFF2F6868), routerConfig: nav),
);
```

**More:** [Routing guide](doc/routing.md)

### Network and gRPC

`lucia_net`: typed data, retries, a cache and cancel, on its own HTTP
client (no `http` or `dio`). `lucia_grpc`: a gRPC client with its own
HTTP/2, and gRPC-Web in the browser (no `package:grpc`).

```dart
import 'package:lucia_net/lucia_net.dart';

class User {
  User(this.id, this.name);
  factory User.fromJson(Map<String, dynamic> json) =>
      User(json['id'] as int, json['name'] as String);
  final int id;
  final String name;
}

final net = Net(baseUrl: 'https://api.shop.dev/v1');

Future<void> load() async {
  final me = await net.get('/me', as: User.fromJson);
  final users = await net.getList('/users', item: User.fromJson);
  print('${me.name}, ${users.length} users');
}
```

**More:** [Network guide](doc/network.md) · [gRPC](packages/lucia_grpc/README.md)

### Log, analytics, crash reporting

App-wide, set per environment, sent to any vendor you choose. Every store
has its own `logger`.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const []);

  void add(String item) {
    set([...state, item]);
    logger.i('added', data: {'item': item, 'count': state.length});
  }
}

void anywhere() {
  Lucia.logger.w('disk almost full', data: {'freeMb': 120});
}
```

**More:** [Services guide](doc/services.md)

## How Lucia compares

Lucia was measured against GetX, BLoC, Riverpod, Provider, MobX, signals
and Redux (and go_router and GetX routing, http and dio, and
package:grpc) on 119 rows: speed, memory, app size, startup, routing,
networking, gRPC, testing and ease of use. Every timing row was run on two
Macs, and the device rows on Android phones and on iOS and Android
simulators.

| Result | Rows |
|---|---|
| Lucia wins | 87 |
| Tie | 28 |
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
| [`lucia_prime`](packages/lucia_prime) | Optional. All of Lucia in one dependency: state, widgets, routing, networking, gRPC, app folders and test helpers. |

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
| `packages/` | The nine packages. Run `flutter pub get` once at the repository root to set up all of them except `lucia_lint` (a pub workspace); run it inside `packages/lucia_lint` for that one. |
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

Each package runs the same way. After adding tests or changing a version,
run `python3 tools/update_badges.py --run` to update the badges from a
real test run (`--check` only reports badges that are out of date). For the device suites see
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
