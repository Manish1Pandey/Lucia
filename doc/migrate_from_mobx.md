<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Moving from MobX to Lucia</h1>

<p align="center"><b>From MobX to Lucia: a mapping table and side-by-side code.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Migration-7A3E9D?style=flat" alt="Migration"> <img src="https://img.shields.io/badge/read-2%20min-1C3C3C" alt="2 min read"></p>

---

**Contents**

- [Mapping](#mapping)
- [Side by side: a todo store](#side-by-side-a-todo-store)
- [What to watch for](#what-to-watch-for)

MobX and Lucia share the core idea: observable values, computed values
that update themselves, and widgets that rebuild for exactly what they
read. Lucia does it without code generation (`build_runner`, `part`
files, `_$Store` mixins), and adds typed async state, persistence, undo
and a router.

You can migrate one store at a time: MobX and Lucia run side by side.

## Mapping

| MobX | Lucia |
|---|---|
| `@observable int count = 0;` | `final count = Cell(0);`, or the state of a `Store<int>` |
| `Observable<T>` | `Cell<T>` |
| `@computed get total => ...` | `late final total = own(Derived(() => ...));` in a store |
| `@action void inc() => count++;` | a store method: `void inc() => set(state + 1);` |
| `runInAction(() {...})` | `batch(() {...})`, or `Lucia.action('name', () {...})` |
| `Observer(builder: (_) => ...)` | `Watch((_) => ...)` |
| `ObservableList` / `ObservableMap` / `ObservableSet` | `ListCell` / `MapCell` / `SetCell` |
| `list.observe((change) => ...)` | `listCell.onChange((c) => ...)` |
| `ObservableFuture` / `ObservableStream` | `AsyncCell<T>` (`load`, `AsyncCell.stream`) |
| `autorun` | `effect(() {...})` (store) or `Effect(() {...})` |
| `reaction(fn, effect)` | `reaction(fn, (previous, next) {...})` |
| `when(predicate, effect)` / `asyncWhen` | `once(predicate, action)` / `await Lucia.until(predicate)` |
| `untracked` | `untracked(() => ...)` |
| `Atom` | `Atom` |
| `spy` | `LuciaObserver`, `Lucia.logger` with `trace` |
| `enforceActions` | `Lucia.actionRule` |
| `mobx_codegen` + `build_runner` | nothing to generate |

## Side by side: a todo store

**MobX** (for comparison; needs `mobx`, `flutter_mobx` and code generation, so it is not compiled with Lucia's docs)

```dart mobx
import 'package:flutter/widgets.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';

part 'todos.g.dart';

class Todos = _Todos with _$Todos;

abstract class _Todos with Store {
  @observable
  ObservableList<String> items = ObservableList<String>();

  @computed
  int get count => items.length;

  @action
  void add(String item) => items.add(item);
}

Widget count(Todos todos) => Observer(builder: (_) => Text('${todos.count}'));
```

**Lucia**

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class TodoStore extends Store<List<String>> {
  TodoStore() : super(const []);

  late final count = own(Derived(() => state.length));

  void add(String item) => set([...state, item]);
}

Widget count(TodoStore todos) => Watch((_) => Text('${todos.count.state}'));
```

Or keep the MobX shape with a list changed in place:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final items = ListCell<String>();
final count = Derived(() => items.length);

void add(String item) => items.add(item);

Widget counter() => Watch((_) => Text('${count.state}'));
```

## What to watch for

- MobX stores are mutable classes; a Lucia `Store` holds one immutable
  state. Use `ListCell` / `MapCell` / `SetCell` where in-place changes
  read better.
- Reactions made outside a store must be disposed; inside a store,
  `effect`, `listen` and `own` stop with it.
- See [the guide](guide.md) for `Derived`, effects and collections.

---

**Where next:** [Your first 5 minutes](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
