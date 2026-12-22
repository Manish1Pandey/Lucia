<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Moving from Provider to Lucia</h1>

<p align="center"><b>From Provider to Lucia: a mapping table and side-by-side code.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Migration-7A3E9D?style=flat" alt="Migration"> <img src="https://img.shields.io/badge/read-2%20min-1C3C3C" alt="2 min read"></p>

---

**Contents**

- [Mapping](#mapping)
- [Side by side: a cart](#side-by-side-a-cart)
- [What to watch for](#what-to-watch-for)

Provider apps already think in "objects placed in the tree". Lucia keeps
that (`Scope` is the `MultiProvider`), and removes the manual parts:
no `notifyListeners()`, no `Selector` or `Consumer` boilerplate, and a
widget rebuilds only for the values it actually read.

You can migrate one `ChangeNotifier` at a time: Provider and Lucia run
side by side.

## Mapping

| Provider | Lucia |
|---|---|
| `ChangeNotifier` + fields + `notifyListeners()` | `Store<State>` + `set(...)` (no manual notify) |
| `ValueNotifier<T>` | `Cell<T>` |
| `ChangeNotifierProvider(create: (_) => M())` | `Scope(create: [M.new])` |
| `MultiProvider(providers: [...])` | one `Scope(create: [A.new, B.new])` |
| `ChangeNotifierProvider.value(value: m)` | `Scope.value(values: [m])` |
| `ProxyProvider` (built from another) | `Scope(create: [A.new, () => B(Scope.read())])`; `DerivedStore` to re-create it when A changes |
| `context.watch<M>()` | `context.of<M>().state` inside `Watch` / `WatchWidget` |
| `context.read<M>()` | `context.of<M>()` |
| `context.select<M, R>((m) => m.x)` / `Selector` | `context.of<M>().select((s) => s.x)` inside `Watch` |
| `Consumer<M>(builder:)` | `Watch((context) => ...)` |
| `FutureProvider` / `StreamProvider` | `AsyncCell<T>` (`load`, `AsyncCell.stream`) |
| `dispose()` of the notifier | `dispose()` of the store; `own(...)` closes owned resources |
| `lazy: false` | `Scope(lazy: false, ...)` |
| `ProviderNotFoundException` | a top-level `StoreRef` never fails: without a `Scope` it uses one app-wide copy |

## Side by side: a cart

**Provider** (for comparison; needs the `provider` package, so it is not compiled with Lucia's docs)

```dart provider
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

class Cart extends ChangeNotifier {
  final List<String> _items = [];
  List<String> get items => List.unmodifiable(_items);
  void add(String item) {
    _items.add(item);
    notifyListeners();
  }
}

Widget app(Widget child) =>
    ChangeNotifierProvider(create: (_) => Cart(), child: child);

class CartBadge extends StatelessWidget {
  const CartBadge({super.key});

  @override
  Widget build(BuildContext context) =>
      Text('${context.select<Cart, int>((c) => c.items.length)}');
}
```

**Lucia**

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const []);
  void add(String item) => set([...state, item]);
}

Widget app(Widget child) => Scope(create: [CartStore.new], child: child);

class CartBadge extends WatchWidget {
  const CartBadge({super.key});

  // Rebuilds only when the length changes.
  @override
  Widget build(BuildContext context) =>
      Text('${context.of<CartStore>().select((items) => items.length)}');
}
```

## What to watch for

- State is replaced, not mutated: `set([...state, item])`. The
  `lucia_lint` package flags `state.add(x)` and offers the fix. For a
  list changed in place, use `ListCell`.
- A widget that reads a store outside `Watch` does not rebuild. In debug
  builds Lucia logs a warning for it, and `lucia_lint` offers the editor
  assist "Wrap with Watch".
- See [the guide](guide.md) for `Scope`, `Watch` and `select`.

---

**Where next:** [Your first 5 minutes](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
