<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Moving from GetX to Lucia</h1>

<p align="center"><b>From GetX to Lucia: a mapping table and side-by-side code.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Migration-7A3E9D?style=flat" alt="Migration"> <img src="https://img.shields.io/badge/read-3%20min-1C3C3C" alt="3 min read"></p>

---

**Contents**

- [Mapping](#mapping)
- [Side by side: a counter page](#side-by-side-a-counter-page)
- [Loading data (StateMixin)](#loading-data-statemixin)
- [What to watch for](#what-to-watch-for)

Lucia covers what GetX apps use day to day: reactive values without
streams, controllers with a lifecycle, context-free access, routing with
dialogs and snack bars, an HTTP client, translations and storage. The
differences: state lives in typed stores that only change through their
own methods, every change is logged with its cause, and stores are
tested without widgets or a global container.

You can migrate one screen at a time: GetX and Lucia run side by side.

## Mapping

| GetX | Lucia |
|---|---|
| `0.obs`, `RxInt`, `Rx<T>` | `0.cell`, `Cell<int>`, `Cell<T>` |
| `count.value++` | `count.value++` on a `Cell` (the same) |
| `Obx(() => ...)` / `GetX<C>(builder:)` | `Watch((context) => ...)` |
| `GetBuilder` + `update()` | `Watch` + `set(...)`; `notify()` after an in-place change |
| `GetxController` | `Store<State>` (state + methods) |
| `onInit` / `onReady` / `onClose` | constructor / `onReady()` (called when a `Scope` or `StoreRef` creates the store) / `dispose()` (and `own(...)`) |
| `Get.put(C())` / `Get.lazyPut(C.new)` | `Scope(create: [C.new])` (lazy by default), or a top-level `StoreRef(C.new)` |
| `Get.find<C>()` | `context.of<C>()`, or `ref.read()` for a `StoreRef` (no context) |
| `Get.put(..., tag: 'a')` | `Scope(create: [...])` per subtree, `StoreRef.family`, or `tag` |
| `permanent: true` / `fenix: true` | a top-level `StoreRef` (app-wide) / `StoreRef` re-creates after `reset()` |
| `Bindings` per route | screen stores in `lucia_router` (`Screen(..., stores: [...])`) |
| `RxList`, `RxMap`, `RxSet` | `ListCell`, `MapCell`, `SetCell` |
| `ever`, `once`, `debounce`, `interval` workers | `reaction(...)`, `once(...)`, `listen(..., debounce:)`, `throttled(...)` |
| `StateMixin` + `obx(onLoading:, onError:, onEmpty:)` | `AsyncStore<T>` + `state.when(loading:, error:, data:, empty:)` |
| `Get.to`, `Get.toNamed`, `Get.offAllNamed`, `Get.back` | `nav.push(user(42))`, `nav.pushNamed(...)`, `nav.goUrl('/path')`, `nav.back()` (`lucia_router`, typed screens) |
| `Get.dialog`, `Get.bottomSheet`, `Get.snackbar` | `nav.dialog`, `nav.sheet`, `nav.snack` |
| `GetMiddleware` | route guards (`guard:`) that follow stores |
| `GetConnect` | `Net` (`lucia_net`): interceptors, retry, cache, sockets |
| `GetStorage` | `with Persist<T>` or `PersistedCell` (no setup; `openStorage()` only to choose another storage) |
| `'hello'.tr`, `Get.updateLocale` | `Translations` (`t('hello')`), `Lucia.locale.set('fr')` |
| `GetUtils.isEmail` | `Validators.email()` with `TextCell` |
| `Get.width`, `context.isPhone` | `LuciaScreen` |

## Side by side: a counter page

**GetX** (for comparison; needs the `get` package, so it is not compiled with Lucia's docs)

```dart getx
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class CounterController extends GetxController {
  final count = 0.obs;
  void increment() => count.value++;
}

class CounterPage extends StatelessWidget {
  const CounterPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.put(CounterController());
    return GestureDetector(
      onTap: c.increment,
      child: Obx(() => Text('${c.count.value}')),
    );
  }
}
```

**Lucia**

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);
  void increment() => set(state + 1);
}

class CounterPage extends StatelessWidget {
  const CounterPage({super.key});

  @override
  Widget build(BuildContext context) => Scope(
    create: [CounterStore.new], // made on first use, disposed with the page
    child: Builder(
      builder: (context) {
        final c = context.of<CounterStore>();
        return GestureDetector(
          onTap: c.increment,
          child: Watch((_) => Text('${c.state}')),
        );
      },
    ),
  );
}
```

The store is disposed when the page leaves, without `Get.delete`, and a
test makes it with `CounterStore()` alone.

## Loading data (`StateMixin`)

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Api {
  Future<List<String>> todos();
}

class TodoStore extends AsyncStore<List<String>> {
  TodoStore(this.api) {
    refresh();
  }
  final Api api;
  Future<void> refresh() => load(api.todos);
}

Widget todos(TodoStore store) => Watch(
  (_) => store.state.when(
    loading: () => const Text('Loading'),
    error: (e) => Text('$e'),
    empty: () => const Text('Nothing yet'),
    data: (items) => Text(items.join(', ')),
  ),
);
```

## What to watch for

- A `Cell` is fine for a single value anyone may set; for business logic,
  write a `Store` so only its methods change it (the analyzer warns when
  other code calls its `set`).
- There is no `Get.find` that throws "not found": a top-level `StoreRef`
  always has a value (an app-wide one is made on first use), and a test
  swaps it with a `Scope` or `StoreRef.resetAll()`.
- See [the guide](guide.md), [routing](routing.md) and
  [network](network.md) for the full APIs.

---

**Where next:** [Your first 5 minutes](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
