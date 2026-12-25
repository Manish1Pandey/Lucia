<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Lucia guide</h1>

<p align="center"><b>Everything in Lucia, in order: stores, widgets, async data, routing, services and tests.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Guide-2F6868?style=flat" alt="Guide"> <img src="https://img.shields.io/badge/read-50%20min-1C3C3C" alt="50 min read"></p>

---

**Contents**

- [Install](#install)
- [Which tool? Use X unless Y](#which-tool-use-x-unless-y)
- [1. Stores](#1-stores)
- [2. Showing stores in Flutter](#2-showing-stores-in-flutter)
- [3. Async data](#3-async-data)
- [4. Repeat calls: tasks](#4-repeat-calls-tasks)
- [5. Derived values and effects](#5-derived-values-and-effects)
- [6. One store per id: families](#6-one-store-per-id-families)
- [7. Persistence and undo](#7-persistence-and-undo)
- [8. Seeing what happens](#8-seeing-what-happens)
- [9. Testing](#9-testing)
- [10. Structuring an app](#10-structuring-an-app)
- [11. A complete small app](#11-a-complete-small-app)
- [12. IDE checks: lucia_lint](#12-ide-checks-lucia_lint)
- [13. Forms and translations](#13-forms-and-translations)
- [14. More store tools](#14-more-store-tools)
- [Troubleshooting: what Lucia's messages mean](#troubleshooting-what-lucias-messages-mean)
- [Limits](#limits)

Lucia keeps the data for each feature in one plain Dart class. That class
is a **store**.

A **widget** is one piece of a Flutter screen. A widget reads stores. It
**rebuilds** (draws itself again) only when the data it read has changed.

There is no extra build step that writes code for you, and no hidden shared
variables that any file can change.

New to Lucia? Read [start.md](start.md) first: four steps, five minutes.

**What to read, in order.** You can build a whole app with sections 1, 2, 3, 7
and 9 plus the small app in section 11. Read those first. Every other section
and every sub-section marked *Advanced* is a tool for one special problem. You
do not need it to start. Come back when you meet that problem.

Lucia is two packages. A package is a library you add to your project:

| Package | Use it for |
|---|---|
| `lucia` | The core: stores, loading data (async), derived values, saving data (persistence), undo. Pure Dart: no Flutter parts, so it also runs on a server or in a command-line program. |
| `flutter_lucia` | Widgets: `Scope`, `Watch`, `React`, `listenable`. It also includes everything in `lucia`, and the test helpers (`storeTest`, `pumpWithStores` and more) for your test files. |

## Install

Open your project's `pubspec.yaml`, add `flutter_lucia` under
`dependencies:`, and run `flutter pub get`. (Or run
`flutter pub add flutter_lucia`, which does both.)

```yaml
dependencies:
  flutter_lucia: ^0.8.0
```

This gets Lucia from pub.dev, the public site where Dart packages are
shared. `flutter_lucia` includes the core `lucia` package, so you add
nothing else.

**From GitHub instead** (for a version that is not on pub.dev yet), use a
`git:` entry. `path:` is the package's folder inside the repository. The
`dependency_overrides` block makes `flutter_lucia` use the core `lucia`
from the same place:

```yaml
dependencies:
  flutter_lucia:
    git:
      url: https://github.com/Manish1Pandey/Lucia
      path: packages/flutter_lucia

dependency_overrides:
  lucia:
    git:
      url: https://github.com/Manish1Pandey/Lucia
      path: packages/lucia
```

To use a copy on your computer, get it first with
`git clone https://github.com/Manish1Pandey/Lucia`. Then, in both entries,
write only `path:` with the folder you cloned into, seen from your project:
for example `path: ../Lucia/packages/flutter_lucia` and
`path: ../Lucia/packages/lucia`.

**Imports.** App files need one import:
`import 'package:flutter_lucia/flutter_lucia.dart';`. It re-exports all of
`package:lucia/lucia.dart`, so it gives you the widgets and every core
part: stores, cells, `Mutation`, `Derived`, `Persist`, `Undo`, saving
(`openStorage`, `FileStorage`) and more. Every example in this guide uses
only this import.

Test files also import `package:flutter_lucia/testing.dart`. It has
Lucia's test helpers and all of `flutter_test` (`test`, `expect`,
`testWidgets`), so you add no test package. App code never imports it, so
it adds nothing to the app. (Older tests that import
`package:lucia_test/lucia_test.dart` still work: that package exports the
same helpers.)

A pure Dart program with no Flutter (a server, a command-line tool)
depends on `lucia` and imports `package:lucia/lucia.dart` instead.
Everything except the widgets works the same.

Every Dart code block on this page is a whole file. A test compiles all of
them each time the tests run.

## Which tool? Use X unless Y

Lucia often has more than one way to do a job. Start with the first
column. Move to the other tool only when the "unless" is true for you.

| To | Use | Unless |
|---|---|---|
| hold one value | a cell: `0.cell` (§1) | only the class itself may change it: a `Store<T>` (§1) |
| hold a feature's data and its methods | a `Store<T>` (§1) | it is a few values with no rules: a plain class that holds cells (§1) |
| hold a list, set or map | `ListCell`, `SetCell`, `MapCell` (§1) | it is one field of a bigger state: keep it in the store's state and replace it, `set([...state, item])` |
| load data | `AsyncCell<T>` (§3) | you need your own methods: a subclass of `AsyncStore<T>`; it is a button's action (Pay, Submit): a `Mutation<T>`; it fetches again when another value changes: `AsyncDerived` (§3) |
| work out a value from others | `Derived(() => ...)` (§5) | the work is async: `AsyncDerived` (§3) |
| run code when something changes (a side effect) | in a store, `effect(() => ...)` (§5); in the UI (go to a screen, show a message), `React(...)` (§2) | it should run only once: `once(...)` (§5); you need the old value too, or a pause after typing: `listen(...)` (§14) |
| save data between app starts | `with Persist<T>` on the store (§7) | you save one value of a store: `PersistedCell`; a list, set or map: `ListCell.persisted(...)` and the like (§7) |
| show data on screen | `Watch((context) => ...)` (§2) | you prefer a widget class with no wrapper: `WatchWidget` (§2) |
| get a store in a widget | `context.of<T>()` (§2) | the store is app-wide and has no `Scope`: a `StoreRef` (§2) |

For later, and marked *Advanced* in §3: server data shown on many screens
(`CachedQuery`), a list loaded page by page (`PagedCell`), and writes made
offline that are sent later (`SyncQueue`).

## 1. Stores

A store holds one piece of data, called its `state`. It also holds the
functions that change the state. A function inside a class is called a
*method*.

Change the state with `set` or `update`. Only code inside the store may do
this. If code outside the store tries, the editor shows a warning named
`invalid_use_of_protected_member`. The code still runs, but treat the
warning as an error.

If you set the same value again, nothing happens.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);

  void increment() => set(state + 1);
  void add(int amount) => update((count) => count + amount);
  void reset() => set(0);
}
```

For one value that any code may change, use a cell. Write `.cell` after
the value, like `false.cell`.

- `cell.value` reads the value.
- `cell.value = ...` changes it.
- `'$cell'` puts the value into text. (The `$` puts a value inside a string.)

A cell is a small store, so `cell.value` is the same as `cell.state`. This
guide writes `.value` for a `Cell` (and a `TextCell`) and `.state` for
everything else: stores, `Derived`, `AsyncCell`. Those have no `.value`.

You can ignore `set` and `update` on cells for now.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

final darkMode = false.cell;
final tags = <String>[].cell;

void toggle() => darkMode.value = !darkMode.value;
void addTag(String tag) => tags.value = [...tags.value, tag];
```

The `!` means "not", so `toggle` flips `darkMode` between true and false.

A simple screen needs no store class at all. Any plain class that holds
cells can do the job. This guide calls such a class a *controller*.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class Counter {
  final count = 0.cell;
  void increment() => count.value++;
}
```

Use a `Store` (a class that extends `Store`) when only the class itself
may change its data. Use it too when the screen loads data from a server,
saves data between app starts, or needs undo. Those are covered later in
this guide.

A store can keep cells and other helpers in its fields (variables that
belong to the class). Put each one in a `late final` field. `late final`
means: set once, a little later. Make a cell field with `cell(...)`;
`mutation()`, `persistedCell(...)` and (in Flutter) `textCell()` make the
other common fields the same way. Wrap any other helper (`Derived`,
`AsyncCell`, ...) in `own(...)`; `own(Cell(...))` is the same as
`cell(...)`. Every store in this guide does one or the other.

Lucia cleans up each one (called *disposing*) when the store is removed.
That stops timers and pending work when the screen goes away:

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class SearchStore extends Store<List<String>> {
  SearchStore() : super(const []);

  late final query = cell('');
  late final saving = mutation<void>();
  late final count = own(Derived(() => state.length));
}
```

Do not change a state object in place. Make a new one and give it to
`set`. This is what *immutable* means.

For several fields, use a record (a small bundle of named values, like
`(name: 'Ana', age: 30)`) or a class with a `copyWith` method. A `copyWith`
method makes a copy with one or two fields changed. The `typedef` line below
only gives the record type a short name, `Profile`.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

typedef Profile = ({String name, int age});

class ProfileStore extends Store<Profile> {
  ProfileStore() : super((name: 'Ana', age: 30));

  void rename(String name) => set((name: name, age: state.age));
  void birthday() => set((name: state.name, age: state.age + 1));
}
```

### Lists, sets and maps changed in place

`ListCell`, `SetCell` and `MapCell` change in place. A normal list is copied
every time you change it. These three change the same object instead, so
adding one item to a list of 10,000 is fast.

Each one works like its normal Dart type. A `List` keeps items in order. A
`Set` keeps only unique items. A `Map` pairs keys with values. So a
`ListCell` works wherever a `List` works, and so on.

Inside `Watch`, reading the length or an item makes `Watch` follow that
list. Each call such as `add`, `removeWhere` or `sort` counts as one change,
and `Watch` draws again. A call that changes nothing does not draw again.

A list, set or map cell is a store on its own. You can put it straight into
a `Scope` (section 2 explains `Scope`). Or you can keep several of them in
one plain controller class:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

// A ListCell straight in a Scope: no store class.
Widget shoppingList() => Scope(
  create: [() => ListCell<String>(['milk'])],
  child: Builder(
    builder: (context) {
      final items = context.of<ListCell<String>>();
      return Column(
        children: [
          GestureDetector(
            onTap: () => items.add('bread'),
            child: const Text('Add bread'),
          ),
          Watch((_) => Text('${items.length} items: ${items.join(', ')}')),
        ],
      );
    },
  ),
);

// Several collections in one plain controller class.
class Shopping {
  final items = ListCell<String>();
  final bought = SetCell<String>();
  final notes = MapCell<String, String>();

  void add(String item) => items.add(item);
  void toggle(String item) =>
      bought.contains(item) ? bought.remove(item) : bought.add(item);
  void note(String item, String text) => notes[item] = text;
}
```

A `MapCell` is a real `Map`, so you can pass it wherever a `Map` is
expected. To change one key's value, use `update(key, fn)`, the same as a
normal `Map`. Here `fn` is a function you give, which computes the new
value. To replace the whole map, use `set`.

`Watch` does not notice a change made inside one item, such as a field of an
object in the list. Replace the whole item instead: `items[i] = changed`.

## 2. Showing stores in Flutter

`Scope` creates stores for the screens inside it. When it is removed from
the screen, it cleans the stores up (disposes them).

In the list, write the class name with `.new`, like `AuthStore.new`. This
gives Lucia the function that builds the store. That function is called a
*factory*. Each store is built the first time something asks for it. A store
that needs another store reads it with `Scope.read()` inside its factory.
`Scope.read()` takes its type from where its result goes:
`CartStore(Scope.read())` reads an `AuthStore`, because that is what the
`CartStore` constructor takes.

`Watch` draws itself again when a store or cell it read in its builder
changes (`.value`, `.state`, `select`). Like any widget, it also draws again
when its parent does, or when a Flutter value it read (such as
`MediaQuery.of(context)`) changes.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class AuthStore extends Store<String?> {
  AuthStore() : super(null);
  void logIn(String user) => set(user);
}

class CartStore extends Store<List<String>> {
  CartStore(this.auth) : super(const []);
  final AuthStore auth;
  void add(String item) => set([...state, item]);
}

Widget app() => Scope(
      create: [AuthStore.new, () => CartStore(Scope.read())],
      child: Watch((context) {
        final cart = context.of<CartStore>();
        return Text('${cart.state.length} items');
      }),
    );
```

Always write the type: `context.of<CartStore>()`. Without `<T>`, and with
no type Dart can work out, `context.of()` asks for any object and returns
the first store of the nearest `Scope`, with no error.

Use `select` to read one field of a state. The widget then draws again only
when that field changes.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

typedef Profile = ({String name, int age});

class ProfileStore extends Store<Profile> {
  ProfileStore() : super((name: 'Ana', age: 30));
  void birthday() => set((name: state.name, age: state.age + 1));
}

// Does not rebuild on birthdays.
Widget name() => Watch(
      (context) => Text(context.of<ProfileStore>().select((p) => p.name)),
    );
```

Already have a store? For example, a test made one, or the screen before
this one did. Pass it in with `Scope.value`. A `Scope.value` does not clean
up the store. Whoever made the store must clean it up.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);
}

Widget detail(CounterStore counter, Widget child) =>
    Scope.value(values: [counter], child: child);
```

A `Store` can have its own `onReady()` method. A `Scope` (or `Scope.watch`)
that creates the store calls it once, after the first frame (the first
picture the user sees) that shows the store. Use it for work that needs the
screen to be on show. An app-wide `StoreRef` store gets it soon after it is
made. A store passed in with `Scope.value`, or made by your own code (inside
another store, in a test), never gets it: call that code yourself.

### Declare a store once: `StoreRef`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

A `StoreRef` is a name for a store. You write it once, outside any class (at
the top level of the file).

`of(context)` gets the store. `context` is the handle that tells a widget
where it sits on screen. `of` looks for the nearest `Scope` that has the
store. If none does, it uses one shared copy for the whole app, made the
first time. So it never fails with "not found".

A test can swap the real store for a fake one (a stand-in) by putting the
fake in a `Scope`.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class AuthStore extends Store<String?> {
  AuthStore() : super(null);
  void logIn(String user) => set(user);
}

class CartStore extends Store<List<String>> {
  CartStore(this.auth) : super(const []);
  final AuthStore auth;
  void add(String item) => set([...state, item]);
}

final auth = StoreRef(AuthStore.new);
final cart = StoreRef(() => CartStore(auth.read()));

// No Scope needed: one app-wide CartStore.
Widget badge() => Watch((context) => Text('${cart.of(context).state.length}'));

// One CartStore per checkout flow, disposed with it.
Widget checkout(Widget child) => Scope(create: [cart.create], child: child);
```

`read()` gives the same store with no `context`. Use it inside another
store's factory, for example. `reset()` cleans up the shared copy.
`StoreRef.resetAll()` does this for every `StoreRef`. Use it in `tearDown`,
the code that runs after each test.

Use `StoreRef.family` when you need one store per id. For example, one
product store for each product id. The factory takes one value: the id.

- Inside a `Scope` that lists the family, each id gets its own store. The
  `Scope` cleans it up.
- Outside a `Scope`, each id gets one shared store for the whole app.
- With `autoDispose: true`, a shared store is cleaned up as soon as no
  screen uses it.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class ProductStore extends Store<String> {
  ProductStore(String id) : super('product $id');
}

final product = StoreRef.family(ProductStore.new, autoDispose: true);

Widget title(String id) =>
    Watch((context) => Text(product(id).of(context).state));
```

### One screen, one object: `Scope.watch`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`Scope.watch(create, builder)` does four things:

- It creates the object when the screen appears. `create` is the function
  that builds it.
- It draws the screen again when the object's values change.
- Child widgets get the object with `context.of<T>()`.
- It cleans the object up when the screen goes away.

`Scope.watch` calls a store's `onReady()` the same way a `Scope` does
(the `Greeting` below).

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class Counter {
  final count = 0.cell;
  void increment() => count.value++;
}

Widget counter() => Scope.watch(Counter.new, (c) => GestureDetector(
      onTap: c.increment,
      child: Text('Clicks: ${c.count.value}'),
    ));

class Greeting extends Store<String> {
  Greeting() : super('');

  @override
  void onReady() => set('Welcome back');
}

Widget greeting() => Scope.watch(Greeting.new, (g) => Text(g.state));
```

### Side effects in the UI

`React` runs code (navigation, snackbars, dialogs) when a value changes,
without rebuilding its child.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class AuthStore extends Store<String?> {
  AuthStore() : super(null);
}

Widget logoutListener(Widget child) => React<String?>(
      watch: (context) => context.of<AuthStore>().state,
      when: (previous, next) => previous != null && next == null,
      then: (context, _) => Navigator.of(context).popUntil((r) => r.isFirst),
      child: child,
    );
```

Any Flutter widget that takes a `Listenable` works too:
`store.listenable` is a `ValueListenable`.

### No wrapper: `WatchWidget`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

Extend `WatchWidget` instead of `StatelessWidget`. Its `build` is tracked
exactly like a `Watch` builder, so there is no `Watch(...)` to write and one
level less nesting. It is as cheap as `Watch` (one element, no `State`).

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const []);
}

class CartCount extends WatchWidget {
  const CartCount({super.key});

  @override
  Widget build(BuildContext context) =>
      Text('${context.of<CartStore>().state.length} items');
}
```

When the widget needs a `State` (a controller, `initState`), extend
`WatchStatefulWidget`: its `State.build` is tracked too. Add the
`CellsState` mixin and the State's cells are created with `cell(...)` and
disposed for you:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class Clicker extends WatchStatefulWidget {
  const Clicker({super.key});

  @override
  State<Clicker> createState() => _ClickerState();
}

class _ClickerState extends State<Clicker> with CellsState {
  late final count = cell(0);
  late final names = listCell<String>();

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => count.value++,
        child: Text('Clicks: ${count.value}, names: ${names.state.length}'),
      );
}
```

`CellsState` has `cell`, `listCell`, `setCell`, `mapCell`, and `own(x)` for
anything else that must be disposed (a `Derived`, a `Mutation`).

For one value local to a spot in the tree, `CellBuilder` needs no
`StatefulWidget` at all: it keeps a cell made from its first argument while
it stays mounted (a parent rebuild does not reset it), rebuilds when the
cell changes, and disposes it.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget clicks() => CellBuilder(0, (context, count) => GestureDetector(
      onTap: () => count.value++,
      child: Text('Clicks: ${count.value}'),
    ));
```

### Keep a heavy child out of the rebuild: `Watch.child`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`Watch.child` hands your builder a `child` that you built outside it. The
builder runs on every change; the child is not rebuilt.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget scoreboard(Cell<int> score, Widget heavyChart) => Watch.child(
      (context, child) => Column(children: [Text('${score.value}'), child!]),
      child: heavyChart,
    );
```

### Scroll, animation and other Flutter notifiers: `listenable.watch(context)`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

Inside a `Watch`, `WatchWidget` or `WatchStatefulWidget`, call `.watch(context)`
on any Flutter `Listenable` (a `ScrollController`, an `AnimationController`,
a `FocusNode`, a notifier from another package). The widget rebuilds when
it notifies, and stops listening when it no longer asks. On a
`ValueListenable` it also returns the value.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class ScrollOffset extends WatchWidget {
  const ScrollOffset(this.controller, {super.key});
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    controller.watch(context);
    final offset = controller.hasClients ? controller.offset : 0.0;
    return Text('Scrolled ${offset.round()}');
  }
}

Widget levelText(ValueNotifier<int> level) =>
    Watch((context) => Text('Level ${level.watch(context)}'));
```

### Redraw without rebuilding: `WatchPaint`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`WatchPaint` draws on a canvas and repaints when a store it read changes.
Nothing is rebuilt. Use it for a chart, gauge or meter driven by a store.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget meter(Cell<double> level) => WatchPaint(
      size: const Size(200, 20),
      paint: (canvas, size) => canvas.drawRect(
        Offset.zero & Size(size.width * level.value, size.height),
        Paint()..color = const Color(0xFF2E7D32),
      ),
    );
```

### Screen size without a context: `LuciaScreen`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`LuciaScreen.size` is a store with the window size in logical pixels; a
`Watch` that reads it rebuilds when the window is resized or rotated.
(Use `MediaQuery` when you need padding or the keyboard.)

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget layout() => Watch(
      (_) => LuciaScreen.size.state.width > 600
          ? const Text('wide')
          : const Text('narrow'),
    );
```

### Start a store at app start: `Scope(lazy: false)`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

A `Scope` creates a store when it is first read. Pass `lazy: false` to
create every store in the list when the scope appears (for an auth store
that listens for a login, or a socket). Stores that take a key stay lazy,
and so does everything under `Scope.override` in tests.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class AuthStore extends Store<String?> {
  AuthStore() : super(null);
}

Widget app(Widget home) =>
    Scope(lazy: false, create: [AuthStore.new], child: home);
```

### Close something that is not a `Disposable`: `owned`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

A `Scope` already disposes your stores. For anything else (a database, a
socket from another package) wrap its factory in `owned` and say how to
close it. The close runs when the scope goes away, only if the object was
created.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class Database {
  Database.open();
  void close() {}
}

Widget app(Widget home) => Scope(
      create: [owned(Database.open, (db) => db.close())],
      child: home,
    );
```

Read it as usual: `context.of<Database>()`.

### Rebuild only when you say so: `WatchWhen`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`WatchWhen` is `Watch` with a `when(previous, next)` check. `select` reads
the value; the builder runs only when `when` returns true.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget goingUp(Cell<int> score) => WatchWhen<int>(
      select: (_) => score.value,
      when: (previous, next) => next > previous,
      builder: (context, value) => Text('Best so far: $value'),
    );
```

Read stores in `select`, not in the builder: a store read in the builder is
tracked like in `Watch` and would rebuild it on every change.

### Keep state when the system kills the app: `Restore`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

Flutter can restore an app after the system ended its process. Add the
`Restore` mixin to a store (three small methods that turn the state into
plain data and back) and list the store in `RestoreStores`:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CartStore extends Store<List<String>> with Restore<List<String>> {
  CartStore() : super(const []);

  @override
  String get restoreKey => 'cart';

  @override
  Object? toRestorable(List<String> state) => state;

  @override
  List<String> fromRestorable(Object? data) =>
      [for (final item in data! as List) item as String];
}

Widget shop(Widget page) => Scope(
      create: [CartStore.new],
      child: Builder(
        builder: (context) => RestoreStores(
          restorationId: 'shop',
          stores: (context) => [context.of<CartStore>()],
          child: page,
        ),
      ),
    );
```

The app needs a restoration scope (`restorationScopeId: 'app'` on your
`WidgetsApp` or `MaterialApp`). Values must be plain data: numbers, text,
booleans, lists and maps. `Persist` keeps state on disk for good;
`Restore` is the system's own mechanism and lasts only for that restore.

### A `Watch` that reads nothing

In debug builds, a `Watch` or `WatchWidget` whose first build reads no
store logs one line saying it will never update (once per widget type).
Reading a Flutter listenable with `.watch(context)` counts as a read.

## 3. Async data

**Start with `AsyncCell` or a `Mutation`.** They cover most screens. The other rows of the table, and the sub-sections marked *Advanced*, are for later.

Which async tool?

| You need | Use | Starts as | Changed by |
|---|---|---|---|
| One async value, no class to write (search results, a quote) | `AsyncCell<T>` | `AsyncLoading`, or `AsyncData` with `.data(value)` | anyone: public `load`, `loadDebounced`, `reload`, `set` |
| An async value plus your own methods (refresh, filter, paging) | a subclass of `AsyncStore<T>` | `AsyncLoading`, or `AsyncData` with `super.data(value)` | the store's own methods, through the protected `load` |
| An async value fetched for an input read from other stores (detail page for the selected id) | `AsyncDerived(input, fetch)` | `AsyncLoading` | itself: fetches again when the input changes; `reload` |
| A live stream (Firestore, socket, database watcher) | `AsyncCell.stream(() => stream)`, or `listenTo` in an `AsyncStore` | `AsyncLoading` | each stream event or error |
| The loading and error state of an action (a Pay or Submit button) | a `Mutation<T>` field in a store | `null` (idle: nothing run yet) | `run`, `reset`; `isRunning`, `error` |

All of them hold an `Async<T>` (a `Mutation` holds `Async<T>?`), and none
of them rethrows a failure: it becomes `AsyncError` and goes to the observer.

`AsyncStore<T>` holds an `Async<T>`: `AsyncLoading`, `AsyncData` or
`AsyncError`. `load` handles all three, keeps the old data while
reloading, and applies only the newest call's result.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Api {
  Future<String> quote();
}

class QuoteStore extends AsyncStore<String> {
  QuoteStore(this.api) {
    refresh();
  }

  final Api api;

  Future<void> refresh() =>
      load(api.quote, retry: const RetryPolicy(times: 3));
}

Widget quote() => Watch((context) => switch (context.of<QuoteStore>().state) {
      AsyncLoading(:final previousData) => Text(previousData ?? 'Loading…'),
      AsyncData(:final value) => Text(value),
      AsyncError(:final error) => Text('Failed: $error'),
    });
```

`RetryPolicy` retries every failure; give it `when` to retry only some:
`RetryPolicy(times: 3, when: (error) => error is TimeoutException)` fails
at once on any other error.

Or use `when`, which adds an empty state: `empty` is used when the data is
null or an empty list, map or string.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class OrdersStore extends AsyncStore<List<String>> {
  OrdersStore(Future<List<String>> Function() fetch) {
    load(fetch);
  }
}

Widget orders(OrdersStore store) => Watch((_) => store.state.when(
      loading: () => const Text('Loading…'),
      error: (error) => Text('Failed: $error'),
      empty: () => const Text('No orders yet'),
      data: (orders) => Text(orders.join(', ')),
    ));
```

For one-off actions such as submit or pay, use a `Mutation<T>`. Its
`state` is an `Async<T>?`:

- `null`: idle, nothing has run yet (or `reset()` was called).
- `AsyncLoading`: `run` is in progress. Calling `run` again now does not
  start a second run (double taps are dropped); it returns the running
  call's future.
- `AsyncData(value)`: the last run succeeded with `value`.
- `AsyncError(error)`: the last run threw. `run` itself does **not**
  throw: its future completes normally, and the error is stored here and
  sent to the observer (`onError`) like any store error.

To retry, call `run` again: it goes back to `AsyncLoading`. `reset()`
returns to idle.

Three shortcuts let a screen show every state without the `Async`
classes: `isRunning` (a run is in progress), `error` (what the last run
threw, or null) and `isIdle` (nothing has run yet). A Pay button:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CheckoutStore extends Store<int> {
  CheckoutStore() : super(1999);

  late final payment = own(Mutation<void>());

  Future<void> pay() => payment.run(() async {/* call the server */});
}

Widget payButton(CheckoutStore store) => Watch(
  (_) => store.payment.isRunning
      ? const Text('Paying…')
      : GestureDetector(
          onTap: store.pay, // a failed run is retried by running again
          child: Text(store.payment.error == null ? 'Pay' : 'Failed. Retry'),
        ),
);
```

To use the value a run returned, `switch` on `state` (the next example).

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Payments {
  Future<String> pay(int cents);
}

class CheckoutStore extends Store<int> {
  CheckoutStore(this.payments) : super(1999);

  final Payments payments;
  late final payment = own(Mutation<String>());

  Future<void> pay() => payment.run(() => payments.pay(state));
}

Widget payButton(CheckoutStore store) => Watch(
  (_) => switch (store.payment.state) {
    null => GestureDetector(onTap: store.pay, child: const Text('Pay')),
    AsyncLoading() => const Text('Paying…'),
    AsyncError(:final error) => GestureDetector(
      onTap: store.pay, // retry: run again
      child: Text('Failed: $error. Tap to retry.'),
    ),
    AsyncData(:final value) => Text('Paid. Receipt $value'),
  },
);
```

### No store class: `AsyncCell`

For one async value, `AsyncCell<T>` is a ready-made `AsyncStore` whose
`load` is public. `loadDebounced` waits for a quiet time first (a search
box), and `reload` repeats the last fetch (a Retry button).

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget search(Future<List<String>> Function(String q) find) => Scope(
  create: [() => AsyncCell<List<String>>.data(const []), () => TextCell()],
  child: Builder(
    builder: (context) {
      final results = context.of<AsyncCell<List<String>>>();
      final query = context.of<TextCell>(); // the text field's text
      return Column(
        children: [
          EditableText(
            controller: query.controller,
            focusNode: query.focusNode,
            style: const TextStyle(fontSize: 16),
            cursorColor: const Color(0xFF000000),
            backgroundCursorColor: const Color(0xFFCCCCCC),
            onChanged: (q) => results.loadDebounced(
              const Duration(milliseconds: 300),
              () => find(q),
            ),
          ),
          Watch(
            (_) => switch (results.state) {
              AsyncLoading() => const Text('Loading'),
              AsyncError() => GestureDetector(
                onTap: results.reload,
                child: const Text('Retry'),
              ),
              AsyncData(:final value) => Text(value.join(', ')),
            },
          ),
        ],
      );
    },
  ),
);
```

`EditableText` is Flutter's plain text field; with Material, use a
`TextField` the same way. `TextCell` (section 13) keeps its controller and
focus, and the `Scope` disposes both.

### Keep the data on screen while reloading

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

A reload keeps the earlier data in `AsyncLoading.previousData`. Pass
`keepData: true` to `when` and a pull-to-refresh list stays on screen
instead of turning into a spinner; the spinner shows only on the first
load. `refreshing:` gets the kept data too, for a list with a small
progress bar on top. Errors still go to `error`.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget orders(AsyncCell<List<String>> store) => Watch((_) => store.state.when(
      loading: () => const Text('Loading…'),
      error: (error) => Text('Failed: $error'),
      data: (orders) => Text(orders.join(', ')),
      keepData: true, // reloading: the old list stays
    ));

Widget ordersWithBar(AsyncCell<List<String>> store) =>
    Watch((_) => store.state.when(
          loading: () => const Text('Loading…'),
          error: (error) => Text('Failed: $error'),
          data: (orders) => Text(orders.join(', ')),
          refreshing: (orders) => Column(
            children: [const Text('Refreshing…'), Text(orders.join(', '))],
          ),
        ));
```

For a pull-to-refresh list, `AsyncRefresh` does all of it in one widget:
`when` with `keepData: true` under a pull indicator of its own (no Material
import needed), and it rebuilds by itself (no `Watch`). A pull runs `reload()` of an `AsyncCell`,
`AsyncDerived` or `PersistedAsyncCell`, or `refetch()` of a `QueryCell`;
for your own store pass `onRefresh: store.refresh`. `loading` and `error`
are optional (a centred spinner, the error as text), and a failed or empty
load can be pulled again too.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final orders = AsyncCell<List<String>>()..load(() async => ['tea', 'cake']);

class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key});

  @override
  Widget build(BuildContext context) => AsyncRefresh(
    orders,
    error: (e) => Text('Failed: $e'),
    data: (list) => ListView(children: [for (final o in list) Text(o)]),
  );
}
```

Every `Async` also answers these, without a `switch`:

| Getter | Means |
|---|---|
| `isLoading` / `hasError` | loading / the last load failed |
| `isRefreshing` | loading while earlier data is kept |
| `hasData` | there is data to show (loaded or kept) |
| `data` | that data, or null |
| `requireData` | that data; throws when there is none (rethrows the error of a failed first load) |
| `error` / `stackTrace` | what the last load threw, or null |
| `progress` | how far the load is (see below), or null |
| `isRetrying` | a failed fetch is being retried; `AsyncLoading.attempt` says which retry (1, 2, ...). Needs `RetryPolicy(showAttempts: true)`, else retries stay one quiet loading state |

When a `switch` or `when` with every case is more than you need:

- `whenOrNull(data: ...)`: builders are optional; null for a state
  without one.
- `maybeWhen(data: ..., orElse: ...)`: builders are optional; `orElse`
  for the rest.
- `map(loading: ..., error: ..., data: ...)` and `maybeMap(..., orElse:)`:
  each builder gets the whole state object (`AsyncLoading` with its
  `progress` and `attempt`, `AsyncError` with its `stackTrace`).
- `Async.guard(() => fetch())` runs work outside a store and returns
  `AsyncData` or `AsyncError`; it never throws.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget banner(AsyncCell<String> user) => Watch((_) =>
    user.state.whenOrNull(error: (e) => Text('Failed: $e')) ??
    const SizedBox());

Widget status(AsyncCell<String> user) => Watch((_) => user.state.maybeMap(
      loading: (l) => Text(l.attempt > 0 ? 'Retrying (${l.attempt})…' : 'Loading…'),
      orElse: () => const SizedBox(),
    ));

Future<Async<int>> count(Future<int> Function() fetch) => Async.guard(fetch);
```

### Change the data, keep the state: `mapData`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`mapData` converts the data and keeps loading, error and the kept data as
they are (Riverpod's `whenData`):

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

final orders = AsyncCell<List<String>>.data(const ['tea', 'cake']);

// AsyncData(2); while reloading AsyncLoading(previousData: 2).
final orderCount = Derived(() => orders.state.mapData((list) => list.length));
```

### Progress while loading

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`loadWithProgress` gives the fetch a `report` function. Each call sets
`AsyncLoading.progress` (usually 0 to 1) while that load is still the
newest; reports from an older load, or after the result, are ignored.
`AsyncCell` has it publicly, and `reload` repeats it.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Files {
  Future<String> upload(String path, {void Function(double)? onProgress});
}

class UploadStore extends AsyncStore<String> {
  UploadStore(this.files) : super();

  final Files files;

  Future<void> upload(String path) => loadWithProgress(
    (report) => files.upload(path, onProgress: report),
  );
}

Widget uploadView(UploadStore store) => Watch((_) => switch (store.state) {
      AsyncLoading(:final progress) =>
        Text('Uploading ${((progress ?? 0) * 100).round()}%'),
      AsyncData(:final value) => Text('Uploaded: $value'),
      AsyncError(:final error) => Text('Failed: $error'),
    });
```

### Streams into state

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

For Firestore, sockets, database watchers, connectivity: anything that
gives a `Stream`.

- `AsyncCell.stream(() => stream)`: one line, no class. Loading until the
  first event, then each event as `AsyncData`, each error as `AsyncError`
  (reported to the observer; the stream goes on). `reload` opens the
  stream again.
- `listenTo(stream)` inside an `AsyncStore`: the same, from the store's
  own methods. The newest source wins: a second `listenTo`, or a `load`,
  cancels the stream before it.
- `subscribe(stream, onData)` inside any `Store`: calls `onData` for each
  event. Errors go to `onError`, or to the observer.

All three cancel the stream when the store is disposed, so nothing keeps
running after its screen closes, and changes are named after the method
that started them in the log and DevTools.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Repo {
  Stream<List<String>> watchOrders(String userId);
  Stream<bool> connectivity();
}

class OrdersScreenStore extends Store<String> {
  OrdersScreenStore(this.repo, String userId) : super(userId) {
    subscribe(repo.connectivity(), online.set);
  }

  final Repo repo;

  // Live orders: loading, then every update. Cancelled with the store.
  late final orders = own(AsyncCell.stream(() => repo.watchOrders(state)));

  late final online = own(Cell(true));
}

class InboxStore extends AsyncStore<List<String>> {
  InboxStore(this.repo) {
    listenTo(repo.watchOrders('me'));
  }

  final Repo repo;

  void switchUser(String id) => listenTo(repo.watchOrders(id)); // replaces
}
```

### State as a stream

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

Every store and `Derived` has `stream`: each new state, as a broadcast
stream, for packages that take a `Stream`, for `firstWhere`, and for
`emitsInOrder` in tests. Events arrive in a microtask (a listener that
changes a store never runs inside another store's `set`), a `batch`
emits once, and the stream closes when the store is disposed. Until
someone listens it costs nothing.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

void main() {
  test('cart emits each change', () async {
    final cart = Cell(0);
    final expectation = expectLater(cart.stream, emitsInOrder([1, 2]));
    cart.set(1);
    cart.set(2);
    await expectation;
  });
}
```

### Await data and conditions: `future` and `until`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`asyncStore.future` completes with the data: at once when loaded, else
with the next data (or fails with the next error, or if the store is
disposed first). `store.until((state) => ...)` completes with the first
state the test accepts; `Lucia.until(() => ...)` does the same for a
condition over several stores. With `timeout` they fail with a
`TimeoutException` instead of waiting forever. All suit start-up flows.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

Future<void> start(
  AsyncCell<String> config,
  Cell<String?> user,
  Cell<bool> online,
) async {
  final settings = await config.future;
  print('config: $settings');
  final name = await user.until(
    (u) => u != null,
    timeout: const Duration(seconds: 10),
  );
  print('signed in as $name');
  await Lucia.until(() => online.value && user.value != null);
}
```

### Re-fetch when an input changes: `AsyncDerived`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`AsyncDerived(input, fetch)` runs `fetch` for the value `input` returns,
and again whenever that value changes (`input` is tracked like a
`Derived`; reads inside `fetch` are not). The newest input wins: a fetch
still running for an older input is cancelled, as with `restartable`.
Earlier data stays while the next fetch runs (`isRefreshing`), errors
become `AsyncError`, and `reload()` fetches again for the current input.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Api {
  Future<String> product(int id);
}

class CatalogStore extends Store<int> {
  CatalogStore(this.api) : super(1);

  final Api api;

  void pick(int id) => set(id);

  // Fetches product 1 now, then again for each selected id.
  late final product = own(AsyncDerived(() => state, api.product));
}
```

### gRPC calls as stores: `GrpcCell` and `GrpcStreamCell` (`lucia_grpc`)

*Optional package. Skip it unless your app talks to a gRPC server.*

`lucia_grpc` is Lucia's gRPC client (its own HTTP/2 on mobile, desktop and
server; gRPC-Web over `fetch` in browsers; no third-party packages).
`GrpcCell(request, call)` is `AsyncDerived` for a unary call and
`GrpcStreamCell(request, call)` the same for a server stream (it holds the
newest message). When the request changes, or the cell is disposed, the
call in flight is cancelled on the wire. See the
[lucia_grpc README](../packages/lucia_grpc/README.md) and
[migrate_from_grpc.md](migrate_from_grpc.md).

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';

import 'src/generated/helloworld.pb.dart';

final _sayHello = Method<HelloRequest, HelloReply>.proto(
  '/helloworld.Greeter/SayHello',
  HelloReply.fromBuffer,
);

class GreetStore extends Store<String> {
  GreetStore(this.channel) : super('Ada');

  final GrpcChannel channel;

  void rename(String name) => set(name);

  // Calls SayHello now, then again (cancelling the old call) per name.
  late final reply = own(
    GrpcCell(
      () => HelloRequest()..name = state,
      (HelloRequest r) => channel.unary(_sayHello, r),
    ),
  );
}
```

### Server data cached by key: `CachedQuery` (Advanced)

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

When several screens show the same server data (a user, a product, a
list), `CachedQuery` keeps one copy per key and shares it.
`query[key]` is an `AsyncStore` for that key: made and fetched on first
use, the same cell for every reader, and a fetch already running is
shared instead of sent twice. It works like TanStack Query's `useQuery`
or a Riverpod family with `ref.invalidate`.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Api {
  Future<String> userName(int id);
  Future<void> rename(int id, String name);
}

late final Api api;

// Data stays fresh for 30 seconds; then a screen that starts showing it
// fetches again in the background, with the old data still on screen.
final users = CachedQuery<int, String>(
  (id) => api.userName(id),
  staleAfter: const Duration(seconds: 30),
);

class UserName extends StatelessWidget {
  const UserName(this.id, {super.key});
  final int id;

  @override
  Widget build(BuildContext context) => Watch(
    (_) => users[id].state.when(
      loading: () => const Text('...'),
      data: Text.new,
      error: (_) => GestureDetector(
        onTap: users[id].refetch,
        child: const Text('Retry'),
      ),
    ),
  );
}

// Show the new name at once; put the old one back if the server says no.
Future<void> rename(int id, String name) =>
    users[id].optimistic((_) => name, () => api.rename(id, name));
```

What else it does, all optional:

- `staleAfter` (default `Duration.zero`: stale at once; `null`: never,
  until invalidated), `keepFor` (how long an unwatched key stays cached,
  default 5 minutes), `refetchEvery` (polls while watched), `retry`.
- `await users.fetch(id)` gets the data outside widgets (fresh data from
  the cache, otherwise fetched); `prefetch(id)` warms the cache before a
  screen opens.
- `users.invalidate()` (or `invalidate((id) => id == 7)`) marks data
  stale: watched keys fetch again at once, the others when next shown.
- `users.setData(id, value)` and `updateAll(...)` change the cache
  without fetching (after a save returned the new object).
- `users[id].optimistic(change, commit)` shows `change(data)` at once,
  rolls back when `commit` throws (and rethrows), and fetches again
  afterwards.
- Wrap the app in `RefetchOnResume(child: ...)` to refetch stale, watched
  data when the app comes back to the foreground; give it
  `online: yourOnlineCell` to refetch when the network comes back too.

A key nobody watches is disposed after `keepFor`: read `users[id]` each
time instead of keeping the cell in a field.

### Infinite lists: `PagedCell` (Advanced)

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`PagedCell` loads a list page by page. Your function gets a cursor (a
page number, an offset, a token) and returns a `PageResult` with the
items and the next cursor, or `next: null` on the last page. Call
`loadMoreNear(index)` from the item builder and the next page loads as
the user nears the end.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Api {
  Future<List<String>> posts({required int page});
}

class FeedStore extends Store<void> {
  FeedStore(Api api) : super(null) {
    posts = own(
      PagedCell<int, String>((page) async {
        final items = await api.posts(page: page);
        return PageResult(items, next: items.isEmpty ? null : page + 1);
      }, first: 1),
    );
  }

  late final PagedCell<int, String> posts;
}

Widget feed(FeedStore store) => Watch((_) {
  final posts = store.posts;
  return ListView.builder(
    itemCount: posts.items.length + 1,
    itemBuilder: (_, i) {
      if (i == posts.items.length) {
        if (posts.moreError != null) {
          return GestureDetector(
            onTap: posts.retry,
            child: const Text('Retry'),
          );
        }
        return Text(posts.hasMore ? 'Loading...' : 'The end');
      }
      posts.loadMoreNear(i);
      return Text(posts.items[i]);
    },
  );
});
```

The state is an `Async<List<T>>`: loading until the first page, then
data. `refresh()` loads the first page again and keeps the old items on
screen until it arrives (pull-to-refresh). A failed later page leaves
the items alone and sets `moreError`; `retry()` tries the failed step
again. `loadingMore`, `hasMore` and `pageCount` are there for the end of
the list.

### Show a change before the server confirms it

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

A like button should turn red at once, not after the request.
`mutation.runOptimistic(action, apply:, rollback:)` calls `apply` first,
runs `action`, and calls `rollback` if it fails; the mutation becomes
`AsyncError` and the error is reported, as with `run`. Double taps are
dropped while a run is in progress. For cached server data, use
`CachedQuery`'s `optimistic` above.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Api {
  Future<void> like(String postId);
}

class PostStore extends Store<int> {
  PostStore(this.api, this.postId) : super(0);

  final Api api;
  final String postId;
  late final liking = own(Mutation<void>());

  Future<void> like() => liking.runOptimistic(
    () => api.like(postId),
    apply: () => set(state + 1),
    rollback: () => set(state - 1),
  );
}
```

### Send writes later when offline: `SyncQueue` (Advanced)

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`SyncQueue` saves each write to storage at once and sends it when it
can, oldest first, also after the app was closed and opened again. A
failed job is tried again after a growing delay (from `retryDelay`, up
to `maxDelay`); after `maxAttempts` failures it moves to `failed`, where
`retryFailed()` or `discardFailed()` handle it. With `online:`, nothing
is sent while it is false and everything is sent when it turns true.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class Api {
  Future<void> saveNote(Map<String, Object?> note);
}

SyncQueue outbox(Api api, LuciaStorage storage, Readable<bool> online) =>
    SyncQueue(
      storage: storage,
      online: online,
      handlers: {
        'note': (data) => api.saveNote(data! as Map<String, Object?>),
      },
    );

Widget pending(SyncQueue queue) =>
    Watch((_) => Text('${queue.state.length} waiting to send'));
```

`queue.add('note', {'id': 'n1', 'text': 'Hi'})` completes once the job
is saved. Data must be JSON (maps, lists, strings, numbers, booleans).
A job is removed only after its handler finishes, so it can run twice if
the app stops at that moment: let the server ignore repeats (send an id).

## 4. Repeat calls: tasks

*Second step. Read it when a button can be pressed twice before the first call finishes.*

What should happen when a method is called again while it is still
running? Pick one per method. The first argument is the method itself.

| Helper | Repeat call while running |
|---|---|
| `droppable` | Ignored; gets the running call's future |
| `restartable` | Cancels the running call; only the latest result counts |
| `sequential` | Waits its turn |
| `debounced` | Waits until calls stop for a while, then runs once |
| `throttled` | At most once per period |

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class SearchApi {
  Future<List<String>> search(String query);
}

class SearchStore extends Store<List<String>> {
  SearchStore(this.api) : super(const []);

  final SearchApi api;

  Future<void> search(String query) =>
      debounced(search, const Duration(milliseconds: 300), () async {
        set(await api.search(query));
      });
}
```

A cancelled call can no longer change state, even through timers it left
behind.

## 5. Derived values and effects

`Derived` computes a value from stores and recomputes only when something
it read changes. Read it like a store.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

typedef Item = ({String name, int cents});

class CartStore extends Store<List<Item>> {
  CartStore() : super(const []);

  void add(Item item) => set([...state, item]);

  late final total = own(Derived(() => state.fold(0, (sum, i) => sum + i.cents)));
}
```

`effect` runs inside a store whenever what it read changes, and stops
when the store is disposed.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class AuthStore extends Store<String?> {
  AuthStore() : super('ana');
  void logOut() => set(null);
}

class CartStore extends Store<List<String>> {
  CartStore(this.auth) : super(const []) {
    effect(() {
      if (auth.state == null) set(const []); // empty the cart on log-out
    });
  }

  final AuthStore auth;
}
```

`once(condition, action)` runs `action` the first time `condition` is
true, then stops. Stores read in `action` are not watched.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class AuthStore extends Store<String?> {
  AuthStore() : super(null);
  void logIn(String name) => set(name);
}

class WelcomeStore extends Store<String> {
  WelcomeStore(this.auth) : super('') {
    once(() => auth.state != null, () => set('Hello, ${auth.state}!'));
  }

  final AuthStore auth;
}
```

`batch` groups several changes so listeners hear about them once.

## 6. One store per id: families

*Second step. Read it when you need one store for each item (each chat, each product).*

A factory with one parameter makes a family: one store per key, created on
first use. Remove one with `context.evict<T>(key)`.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class ProductStore extends Store<int> {
  ProductStore(this.id) : super(0);
  final String id;
  void like() => set(state + 1);
}

Widget products() => Scope(
      create: [ProductStore.new],
      child: Watch((context) => Text('${context.of<ProductStore>('p1').state} likes')),
    );
```

Outside widgets, `Family<K, S>` does the same: `family[key]`.

## 7. Persistence and undo

`with Persist<T>` saves the state after each change and restores it on
start. There is nothing to set up: when the first saved value is read,
Lucia opens the default storage, a file in the app's own data folder on
phones and desktops and the browser's `localStorage` on the web. In
tests it uses memory instead (§9).

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class SettingsStore extends Store<bool> with Persist<bool> {
  SettingsStore() : super(false);

  void toggle() => set(!state);

  @override
  String get persistKey => 'settings.dark';

  @override
  Object? toJson(bool state) => state;

  @override
  bool fromJson(Object? json) => json! as bool;
}

void main() {
  SettingsStore().toggle(); // saved; the next run starts dark
}
```

To choose the storage yourself (another folder, encryption, IndexedDB
on the web), set `Lucia.storage` once at the top of `main`, before
anything saved is read: `Lucia.storage = await openStorage();` gives the
same default, opened ahead of time (worth it for a large saved file,
since the default is read the moment it is first needed). Setting it
after Lucia has opened the default throws a `StateError`, because saved
values would end up split over two storages.

`openStorage()` finds the app's folder in Dart alone: no other package
and no `WidgetsFlutterBinding.ensureInitialized()` first. It is the same
folder as `appDataDirectory()` from Lucia's `lucia_paths` package
(Android files folder, `Library/Application Support` on iOS and macOS,
`$XDG_DATA_HOME/<app id>` on Linux, `%APPDATA%\<app>` on Windows).
To keep the file somewhere else, pass `openStorage(directory: path)`, or
use `FileStorage.open(directory)`. Saves are asynchronous: the state goes to the storage in
a microtask right after the change (several changes in a row are saved
once), and `FileStorage` then writes its file in the background, one
write at a time. A store created later in the same run reads the new
value at once, even before that microtask (a change still waiting to be
saved is saved first); a `FileStorage` opened again on the same
directory sees it only after the file write has finished.

### Undo and redo: `Undo`

`with Undo<T>` keeps history: `undo()`, `redo()`, `canUndo`, `canRedo`.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class DrawingStore extends Store<List<String>> with Undo<List<String>> {
  DrawingStore() : super(const []);
  void draw(String shape) => set([...state, shape]);
}
```

### One saved value inside a store: `PersistedCell`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`Persist` saves a whole store. To save one value and leave the rest of a
store unsaved (a lifetime "done" count next to a list that starts empty),
keep it in a `PersistedCell` field: it is a `Cell` saved under its key,
with the same timing as `Persist`. `bool`, `int`, `double`, `num` and
`String` values need no converters; other types take `fromJson:` (and
`toJson:` unless the value is already JSON).

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

typedef Todo = ({int id, bool done});

class TodoStore extends Store<List<Todo>> {
  TodoStore() : super(const []);

  late final doneCount = own(PersistedCell('todo.doneCount', 0));
  late final tags = own(
    PersistedCell<List<String>>(
      'todo.tags',
      const [],
      fromJson: (json) => [for (final t in json! as List) t as String],
    ),
  );

  void markDone(int id) {
    set([for (final t in state) t.id == id ? (id: id, done: true) : t]);
    doneCount.value++;
  }
}
```

### Change what you save: `persistVersion` and `migrate`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

Sooner or later you change the JSON a store saves. Give the store a
version, and say how to turn the old JSON into the new one. Start at 1
(the default, nothing to write); data saved before versions existed counts
as 1.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

/// Version 1 saved a bare bool. Version 2 saves {'dark': bool, 'size': int}.
class ThemeStore extends Store<({bool dark, int size})>
    with Persist<({bool dark, int size})> {
  ThemeStore() : super((dark: false, size: 14));

  @override
  String get persistKey => 'theme';

  @override
  int get persistVersion => 2;

  @override
  Object? toJson(({bool dark, int size}) state) =>
      {'dark': state.dark, 'size': state.size};

  @override
  ({bool dark, int size}) fromJson(Object? json) {
    final map = json! as Map<String, Object?>;
    return (dark: map['dark']! as bool, size: map['size']! as int);
  }

  /// Turns version `fromVersion` JSON into version `fromVersion + 1`.
  /// Called once per step, so you only ever write one step at a time.
  @override
  Object? migrate(int fromVersion, Object? json) => switch (fromVersion) {
        1 => {'dark': json, 'size': 14},
        _ => null, // null: forget the old data, start from the initial state
      };
}
```

`fromJson` only ever sees the current version. The migrated data is saved
back at once. Data saved by a newer app version (the user went back to an
older app) is ignored; the next change saves over it. A `PersistedCell` takes `version:`
and `migrate:` the same way.

### Saved state that goes stale: `persistMaxAge`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

Override `persistMaxAge` to say how long saved state stays good, counted
from when it was saved. Older state is deleted and ignored: the store
starts from its initial state. `persistExpiresAt(state)` sets an exact
time instead, worked out from the state being saved (a login that ends at
a given time); the earlier of the two counts. A `PersistedCell` takes
`maxAge:` and `expiresAt:`.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class DraftStore extends Store<String> with Persist<String> {
  DraftStore() : super('');

  @override
  String get persistKey => 'draft';

  @override
  Duration? get persistMaxAge => const Duration(days: 7);

  @override
  Object? toJson(String state) => state;

  @override
  String fromJson(Object? json) => json! as String;
}
```

### Work offline: `PersistedAsyncStore`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

A store that loads data from a server can keep the last good copy. The
next start shows it at once, marked as saved data, while your `load` fetches
fresh data. Offline, the saved data stays on screen.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class ProductsStore extends PersistedAsyncStore<List<String>> {
  ProductsStore(this.fetch);
  final Future<List<String>> Function() fetch;

  @override
  String get persistKey => 'products';

  @override
  Object? dataToJson(List<String> data) => data;

  @override
  List<String> dataFromJson(Object? json) => [
        for (final item in json! as List) item as String,
      ];

  Future<void> refresh() => load(fetch);
}

Widget products(ProductsStore store) => Watch((_) {
      final state = store.state;
      return Column(children: [
        if (store.isFromCache) const Text('Showing saved data'),
        Text(state.data?.join(', ') ?? 'Loading'),
      ]);
    });
```

What the state is, step by step:

| When | State | `isFromCache` |
|---|---|---|
| First start, nothing saved | `AsyncLoading` | false |
| Start with saved data | `AsyncData(saved, fromCache: true)` | true |
| `refresh()` running | `AsyncLoading(previousData: saved)` | true |
| `refresh()` failed (offline) | `AsyncError(previousData: saved)` | true |
| `refresh()` worked | `AsyncData(fresh)` | false |

Only fresh data is saved, never loading, error or saved-copy states, so
starting offline does not make old data look new. Versions and expiry work
as above. For one async value with no store class, use
`PersistedAsyncCell<T>('key', toJson: ..., fromJson: ...)`; it has `load`
and `reload`.

### Lists, sets and maps: `persisted` and `undoable`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`ListCell`, `SetCell` and `MapCell` have named constructors for saving and
undo. Saved cells restore when they are made. With the default storage
there is nothing to set up. If you choose your own storage, set
`Lucia.storage` before you make them.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

final tags = ListCell<String>.persisted('tags');
final scores = MapCell<String, int>.persisted('scores', undo: true);
final selection = SetCell<int>.undoable();

void demo() {
  tags.add('urgent'); // saved in a microtask; a batch is saved once
  scores['ann'] = 3;
  scores.undo(); // back to before the change
  scores.redo();
  selection.add(1);
  if (selection.canUndo) selection.undo();
}
```

`String`, `int`, `double`, `num` and `bool` elements need nothing else; for
other elements give `fromJson:` (and `toJson:` unless they are JSON).
Map keys saved as text: `String` and `int` work as they are, others take
`keyToJson:` and `keyFromJson:`. `persistVersion:`, `migrate:`,
`persistMaxAge:` and `persistExpiresAt:` work as above (the JSON is the
whole list, a list for a set, an object for a map). Undo keeps one copy of the
collection plus a small difference per step (`historyLimit:`, default 100),
so a long history costs little memory; each change still compares the old
and new contents once, which is linear in the size of the collection. A
`batch` is one step. On a cell made without these, `undo()` does nothing and costs nothing.

### Web storage

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

On the web there are no files. `WebStorage` keeps state in the browser's
`localStorage` (about 5 MB per site; it survives reloads). Use it directly,
or let Lucia pick: `await openStorage()` (§7) gives `WebStorage` in a
browser and `FileStorage` in the app's folder elsewhere (with
`directory:`, in that folder). For one startup line that runs everywhere,
use `openStorage()`: on the web it opens the same `localStorage` storage
as the default.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

Future<void> start(String folderOutsideTheBrowser) async {
  Lucia.storage = await openStorage(directory: folderOutsideTheBrowser);
}
```

More than 5 MB: `IndexedDbStorage.open()` (or `openStorage(web:
WebBackend.indexedDb)`) keeps state in IndexedDB. `LuciaStorage` reads are
synchronous and IndexedDB is not, so it loads everything into memory once at
start and writes go to the database in the background; the data must fit in
memory. `localStorage` stays the default because it needs no waiting and
no memory copy.

### Log out: clear everything saved

`await Lucia.clearPersisted();` deletes everything in `Lucia.storage`
(`storage.clear()` does the same on one storage). Stores keep their
current state in memory and save again at their next change. The built-in
storages can clear; a storage you wrote needs `implements ClearableStorage`
and a `clear()` method (adding a method to `LuciaStorage` itself would
break existing storages). Every key your stores and persisted cells save
in `Lucia.storage` is deleted, whatever its shape (`cart.items:user1`
too). On the web there are two exceptions: a key that starts with another
`WebStorage`'s prefix (a key `admin:x` while `WebStorage(prefix:
'lucia:admin:')` is in use), and, once, on a site that ran lucia_paths
0.8.1, the `lucia:<name>:` items found next to that version's
`lucia:lucia_state.json:` items when `storageInAppData()` first opens
(they are taken to be 0.8.1's named storages and are kept). A storage you opened under its own file name (for example
lucia_paths' `storageInAppData(fileName: 'notes.json')`) is a separate storage: clear it as
well (`(storage as ClearableStorage).clear()`).

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

Future<void> logOut() async {
  await Lucia.clearPersisted();
}
```

### Encrypted storage

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`localStorage` and the state file are readable by anyone with the device or
by other scripts on the site. To keep tokens and personal data unreadable,
wrap the storage in a `CipherStorage` and give it a `StorageCipher`.
**Lucia does not ship a cipher**: Dart's SDK has none, and Lucia adds no
packages, so you bring a real one (AES-GCM from a package you trust, with
the key in the platform keystore). A made-up cipher would only look safe.

```dart
import 'dart:convert';

import 'package:flutter_lucia/flutter_lucia.dart';

/// The AES-GCM object from the package you chose.
abstract interface class Aes {
  List<int> seal(List<int> plain);
  List<int> open(List<int> sealed); // throws if changed or the key is wrong
}

final class AesCipher implements StorageCipher {
  AesCipher(this._aes);
  final Aes _aes;

  @override
  String encrypt(String plain) => base64.encode(_aes.seal(utf8.encode(plain)));

  @override
  String decrypt(String sealed) =>
      utf8.decode(_aes.open(base64.decode(sealed)));
}

void start(LuciaStorage inner, Aes aes) {
  Lucia.storage = CipherStorage(inner: inner, cipher: AesCipher(aes));
}
```

The values are encrypted; the keys (`persistKey`) are not. A value that
cannot be decrypted (wrong key, changed) is treated as not saved, and
`CipherStorage(onError:)` tells you. State saved before you turned
encryption on is plain: pass `acceptPlain: true` for one release to read
it; the next save encrypts it.

## 8. Seeing what happens

*Optional. Everything here is for finding bugs. The app runs the same without it.*

Every change is a transition: store, method name, previous and next state,
time. Method names are captured automatically in debug builds.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class PrintObserver extends LuciaObserver {
  @override
  void onTransition(Transition<Object?> transition) {
    print(transition); // CounterStore.increment: 0 -> 1
  }
}

void start() {
  Lucia.observer = PrintObserver();
  Lucia.log = TransitionLog(limit: 500); // for export and time travel
}
```

Give a change an explicit name, and optional data, with `action`. The
name and data reach the observer and `Lucia.log` with its JSON export; the
name also reaches crash breadcrumbs and `onError`. This holds in every
build, including release builds (where automatic method names are off),
and after an `await`. `action` returns what
its body returns.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const []);

  void add(String item) =>
      action('add', () => set([...state, item]), data: item);

  Future<void> checkout() => action('checkout', () async {
        await Future<void>.delayed(const Duration(seconds: 1));
        set(const []);
      });
}
// Observer: CartStore.add(apple): [] -> [apple]
```

An observer also hears `onCreate` and `onDispose` for every store, and
`onError` for failed methods. `MultiObserver` sends everything to several.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class Lifecycle extends LuciaObserver {
  final live = <Readable<Object?>>{};

  @override
  void onCreate(Readable<Object?> store) => live.add(store);

  @override
  void onDispose(Readable<Object?> store) => live.remove(store);
}

class Errors extends LuciaObserver {
  @override
  void onError(Readable<Object?> store, String method, Object error, StackTrace stackTrace) =>
      print('$method failed: $error');
}

void start() => Lucia.observer = MultiObserver([Lifecycle(), Errors()]);
```

`Lucia.log` keeps recent transitions. `toJson()` exports them for a bug
report; `jumpTo(i)` shows every store as it was after change `i`, and
`resume()` returns to the live states (debug builds only).

### Strict actions (optional)

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

For teams that want every change named, as BLoC events force: set
`Lucia.actionRule`. With `ActionRule.warn` a change outside an `action`
logs a warning (once per store and method); with `ActionRule.required` it
throws in debug and profile builds and warns in release. `Lucia.action`
names changes made outside stores, for example to a `Cell`. Undo/redo,
persistence, time travel and a store's own `effect` bodies are always
allowed.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

final selected = Cell<int?>(null);

void start() => Lucia.actionRule = ActionRule.required;

void pick(int id) => Lucia.action('pick', () => selected.set(id), data: id);
```

### DevTools

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

Open Flutter DevTools and choose the **lucia** tab. It lists live stores
with their state and records changes with method names. Tap a change, or
drag the slider, to move the running app back to that moment; **Back to
live** returns. Nothing runs until the panel is opened, and the tab is not
part of release builds.

Stores hold nothing for DevTools: the panel finds them on the app's heap
through the VM service, so stores made before DevTools connected are
listed too. (Web apps are the exception: their VM service cannot list
objects, so the panel shows the stores made since it connected.) A cell
changed from app code shows up as `set` or `update`.

Give a store a `label` to name it in the panel instead of its type, handy
when several stores share one (two `Cell<int>`s):

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

final count = Cell(0, label: 'count');
final ids = ListCell<int>()..label = 'ids';

class CartStore extends Store<List<String>> {
  CartStore() : super(const [], label: 'cart');
}
```

A store without a label holds nothing for it.

## 9. Testing

Stores are plain classes, so tests need no widgets. `storeTest` builds a
store, runs `act` and checks the states it emitted. The test helpers come
with `flutter_lucia`: a test file needs only
`import 'package:flutter_lucia/testing.dart';` (it includes
`flutter_test`).

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);
  void increment() => set(state + 1);
}

void main() {
  storeTest<CounterStore>('increments',
      build: CounterStore.new, act: (s) => s.increment(), expect: [1]);

  storeTest<CounterStore>('starts from a seed, skips the first state',
      build: CounterStore.new,
      seed: () => 10,
      act: (s) => s
        ..increment()
        ..increment(),
      skip: 1,
      expect: [12]);
}
```

Options: `seed` (start state, not emitted), `skip`, `wait` (for debounced
work), `errors` (errors reported to the observer) and `verify`.

Stores with `Persist` and `PersistedCell`s work in every test without
setup: while `Lucia.storage` is not set, each test (`test`, `testWidgets`,
`storeTest`) gets its own empty in-memory storage, so no test sees
another's saved values and no file is touched. A new store reads back a
saved value at once: "survives a restart" is two lines.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

class Visits extends Store<int> {
  Visits() : super(0);
  late final total = own(PersistedCell('visits.total', 0));
}

void main() {
  test('the total survives a restart', () {
    Visits().total.value = 3;
    expect(Visits().total.value, 3); // a new store, as after a restart
  });

  test('each test starts empty', () {
    expect(Visits().total.value, 0);
  });
}
```

To test with a real storage, set `Lucia.storage` in the test (a
`FileStorage` on a temporary folder, say); a storage you set always
wins. `useMemoryStorage()` still works, and is no longer needed.

Plain `test()`s that build stores themselves need no `dispose()` line per
test: call `disposeStoresAfterEachTest()` once at the top of `main` (or a
`group`). After each test it disposes every store the test made and left
undisposed, newest first, and resets the `StoreRef` instances the test
made, so the next test reads fresh ones. Stores and `StoreRef` instances
that existed before the test (made in `main` or `setUpAll`) are kept.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

final cartRef = StoreRef(ListCell<int>.new);

void main() {
  disposeStoresAfterEachTest();

  test('total', () {
    final cart = ListCell<int>()..addAll([10, 30]);
    expect(cart.fold(0, (sum, p) => sum + p), 40);
  });

  test('the app-wide cart starts empty in every test', () {
    expect(cartRef.instance, isEmpty);
    cartRef.instance.add(1);
  });
}
```

For widget tests, `whenStates` puts a store into given states without
running its logic:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

class QuoteStore extends AsyncStore<String> {}

void main() {
  testWidgets('shows the quote', (tester) async {
    final store = QuoteStore();
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Scope.value(
        values: [store],
        child: Watch((context) => Text(switch (context.of<QuoteStore>().state) {
              AsyncData(:final value) => value,
              _ => 'Loading…',
            })),
      ),
    ));
    await whenStates<Async<String>>(store, [const AsyncData('Keep it simple.')]);
    await tester.pump();
    expect(find.text('Keep it simple.'), findsOneWidget);
  });
}
```

### Seeding and faking the stores a screen creates

A screen usually creates its own stores: `Scope(create: [Cart.new], ...)`.
A test does not have to change that screen to give it a starting cart or a
fake: `pumpWithStores` (or the widget `Scope.override`) puts given stores in
place of the ones any `Scope` inside would create, from the first frame.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

typedef Cart = ListCell<String>;

class CartBadge extends StatelessWidget {
  const CartBadge({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: Scope(
          create: [Cart.new], // the screen's own store
          child: Watch((context) => Text('Cart: ${context.of<Cart>().length}')),
        ),
      );
}

void main() {
  testWidgets('starts with two items', (tester) async {
    await tester.pumpWithStores(const CartBadge(), stores: [Cart(['tea', 'plum'])]);
    expect(find.text('Cart: 2'), findsOneWidget);
  });
}
```

- **Matching.** When a `Scope` below is about to create the type being read
  (`context.of<Cart>()`, or `Scope.read()` in a factory), it takes the store
  of that type from `stores` and never calls its own factory. At any depth,
  through nested scopes; the nearest override wins. Where no scope below
  creates the type, the stores are provided directly, like `Scope.value`.
- **`StoreRef`.** `stores` also replaces a `StoreRef<T>`'s app-wide instance
  for `ref.of(context)`. To replace one reference or one family member
  exactly, use `refs: [cartRef.overrideWith(cart), productRef('p1').overrideWith(fake)]`
  (type-checked: the value must be the reference's type). It is used for
  `ref.of(context)`, `ref.read()` inside factories, and where a scope below
  registers `ref.create`. Other family members are made as usual.
- **Ownership.** The test owns the stores: no scope disposes them.
  `pumpWithStores` disposes them when the test ends (`dispose: false` keeps
  them).
- **Tests only.** `Scope.override` and `overrideWith` are
  `@visibleForTesting` (the analyzer warns in app code), `Scope.override`
  throws when the app is not running under a test binding, and release
  builds compile it away to its child.
- Overrides reach what is looked up through the widget tree. Code that
  reads `ref.instance`, or `ref.read()` outside a factory, still gets the
  app-wide instance: reset it with `StoreRef.resetAll` in `tearDown`.

### Shorter tests: fake time, async matchers, tester steps

`package:flutter_lucia/testing.dart` has one-line helpers for the steps most
tests repeat.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

Future<List<String>> search(String q) async => ['$q 1', '$q 2'];

final cart = 0.cell;

class ShopPage extends StatelessWidget {
  const ShopPage({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: GestureDetector(
      onTap: () => cart.value++,
      child: Watch((context) => Text('Cart: ${cart.value}')),
    ),
  );
}

void main() {
  // timeTest: a fake clock. Debounces and delays run when you move it.
  timeTest('debounce makes one request', (time) async {
    final results = AsyncCell<List<String>>.data(const []);
    await time.each(['a', 'ap', 'app'], 50, (q) {
      results.loadDebounced(const Duration(milliseconds: 300), () => search(q));
    });
    await time.ms(400);
    expect(results, isAsyncData(hasLength(2))); // matcher on the store
  });

  testWidgets('tap adds to the cart', (tester) async {
    await tester.pumpWidget(const ShopPage());
    await tester.tapText('Cart: 0'); // tap, rebuild
    tester.expectText('Cart: 1');
  });
}
```

- **`timeTest(name, (time) async {...})`**: `time.ms(n)`, `time.seconds(n)` move
  the fake clock; `time.each(values, gapMs, action)` runs `action` for each
  value and moves the clock `gapMs` after each. No real waiting.
- **`isAsyncLoading`, `isAsyncData([value])`, `isAsyncError([error])`**:
  match an `Async` state or a store holding one. `value` and `error` may be
  values or matchers.
- **Tester steps**: `typeText(text, [settle])`, `tapText(text)`,
  `expectText(text)`, `expectTexts([...])`.

## 10. Structuring an app

- **One store per feature**, named after it: `AuthStore`, `CartStore`.
- **Data access in plain classes** (repositories, API clients), passed into
  stores through their constructors. Stores hold state and rules; they do
  not know about widgets.
- **Widgets only read and call**: `context.of<X>().state` in `Watch`,
  `context.of<X>().method()` in callbacks.
- **Provide stores where they are used**: app-wide stores in a `Scope` at
  the top, screen stores in a `Scope` around the screen, so they are
  disposed with it.

## 11. A complete small app

A todo list with add, tick, delete, a filter and a "left" count, plus its
tests. It uses one store, a `Cell` for the filter, a `TextCell` for the
text field and two `Derived` values. The store owns the field's text (and
the `TextEditingController` and `FocusNode` the field needs, disposed with
the store), so the screen is a `StatelessWidget`. `TextCell` comes from
`flutter_lucia`; keep it out of stores you share with pure-Dart code.

It uses only Flutter's own widgets (no UI kit), and needs only
`flutter_test` in `dev_dependencies` (the test helpers come with
`flutter_lucia`); with Material or Cupertino, swap
in their text field, chips and list tiles. Everything is in one file here so the
test suite can run it; in an app, put the store in `lib/todo_store.dart`,
the widgets in `lib/main.dart` with `void main() => runApp(const
TodoApp());`, and `main()` below in `test/todo_test.dart`.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

// ---- lib/todo_store.dart ----

typedef Todo = ({int id, String title, bool done});

enum Filter { all, active, done }

class TodoStore extends Store<List<Todo>> {
  TodoStore() : super(const []);

  late final filter = cell(Filter.all);
  late final input = textCell();
  int _nextId = 0;

  void add(String title) {
    if (title.trim().isEmpty) return;
    set([...state, (id: _nextId++, title: title.trim(), done: false)]);
  }

  /// Adds what was typed and empties the field.
  void submit() {
    add(input.value);
    input.clear();
  }

  void toggle(int id) => set([
    for (final t in state)
      t.id == id ? (id: t.id, title: t.title, done: !t.done) : t,
  ]);

  void delete(int id) => set([
    for (final t in state)
      if (t.id != id) t,
  ]);

  late final remaining = own(Derived(() => state.where((t) => !t.done).length));

  late final visible = own(
    Derived(
      () => switch (filter.value) {
        Filter.all => state,
        Filter.active => [for (final t in state) if (!t.done) t],
        Filter.done => [for (final t in state) if (t.done) t],
      },
    ),
  );
}

// ---- lib/main.dart ----

// void main() => runApp(const TodoApp());

class TodoApp extends StatelessWidget {
  const TodoApp({super.key});

  @override
  Widget build(BuildContext context) => Scope(
    create: [TodoStore.new],
    child: WidgetsApp(
      color: const Color(0xFF2962FF),
      textStyle: const TextStyle(fontSize: 16, color: Color(0xFF000000)),
      pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
        settings: settings,
        pageBuilder: (context, _, _) => builder(context),
      ),
      home: const TodoScreen(),
    ),
  );
}

class TodoScreen extends StatelessWidget {
  const TodoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final todos = context.of<TodoStore>();
    return Column(
      children: [
        Watch((_) => Text('${todos.remaining.state} left')),
        EditableText(
          controller: todos.input.controller,
          focusNode: todos.input.focusNode,
          style: const TextStyle(fontSize: 16, color: Color(0xFF000000)),
          cursorColor: const Color(0xFF2962FF),
          backgroundCursorColor: const Color(0xFFCCCCCC),
          onSubmitted: (_) => todos.submit(),
        ),
        Watch(
          (_) => Row(
            children: [
              for (final f in Filter.values)
                GestureDetector(
                  onTap: () => todos.filter.value = f,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      f.name,
                      style: TextStyle(
                        fontWeight: todos.filter.value == f
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Watch(
            (_) => ListView(
              children: [
                for (final todo in todos.visible.state)
                  Row(
                    key: ValueKey(todo.id),
                    children: [
                      GestureDetector(
                        key: ValueKey('toggle-${todo.id}'),
                        onTap: () => todos.toggle(todo.id),
                        child: Text(todo.done ? '[x] ' : '[ ] '),
                      ),
                      Expanded(child: Text(todo.title)),
                      GestureDetector(
                        key: ValueKey('delete-${todo.id}'),
                        onTap: () => todos.delete(todo.id),
                        child: const Text(' delete'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---- test/todo_test.dart ----

void main() {
  storeTest<TodoStore>(
    'add, toggle, delete',
    build: TodoStore.new,
    act: (s) => s
      ..add('Milk')
      ..toggle(0)
      ..delete(0),
    expect: [
      [(id: 0, title: 'Milk', done: false)],
      [(id: 0, title: 'Milk', done: true)],
      <Todo>[],
    ],
  );

  test('filter and count', () {
    final todos = TodoStore()
      ..add('Milk')
      ..add('Bread')
      ..toggle(0);
    expect(todos.remaining.state, 1);
    todos.filter.value = Filter.done;
    expect(todos.visible.state.map((t) => t.title), ['Milk']);
  });

  testWidgets('add, tick and delete from the screen', (tester) async {
    await tester.pumpWidget(const TodoApp());
    await tester.enterText(find.byType(EditableText), 'Milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('1 left'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toggle-0')));
    await tester.pump();
    expect(find.text('0 left'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('delete-0')));
    await tester.pump();
    expect(find.text('Milk'), findsNothing);
  });
}
```

## 12. IDE checks: `lucia_lint`

*Optional. Extra editor warnings. Your app does not need them.*

`lucia_lint` is an analyzer plugin: its warnings show in the editor and in
`dart analyze`. Add it to `analysis_options.yaml`:

```yaml
plugins:
  lucia_lint:
    version: ^0.11.0
    # Optional, the compile-time form of ActionRule.required:
    # diagnostics:
    #   lucia_change_outside_action: true
```

| Rule | Default | Catches |
|---|---|---|
| `lucia_state_mutated` | on | `state.add(x)`, `state[i] = v`, `state.field = v`: no one is notified (quick fix: `set([...state, x])`) |
| `lucia_store_ref_not_top_level` | on | a `StoreRef` made inside a function or as an instance field |
| `lucia_scope_read_outside_factory` | on | `Scope.read()` in widget code, where it throws |
| `lucia_store_not_disposed` | on | a store a `State` creates and never disposes |
| `lucia_change_outside_action` | off | `set` / `update` / `load` / tasks outside `action(...)` (quick fix: wrap the method body) |

Two editor assists need no warning: on a widget, **Wrap with Watch**; on a
`StatelessWidget` class name, **Convert to WatchWidget**. For snippets
(`lstore`, `lasync`, `lwatch`, `lwidget`, `lwhen`, `lscope`, `lref`,
`lstoretest`), copy `tools/vscode/lucia.code-snippets` from the Lucia
repository into your project's `.vscode/` folder.

## 13. Forms and translations

*Optional. Read it when your app has forms or more than one language.*

### Checking text fields

Give a `TextCell` a `validate` function. It gets the text and returns an
error message, or `null` when the text is fine. The message is a value
you read in a `Watch`: `field.error.state`.

`FormCells` groups fields. `isValid` is true while every field passes
(use it to enable a button), `errors` lists the messages shown,
`submit` checks everything, shows all errors, and runs your code only
when all fields are good, and `reset` clears the form.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class LoginStore extends Store<void> {
  LoginStore() : super(null);

  late final email = own(TextCell(validate: Validators.email()));
  late final password = own(TextCell(validate: Validators.minLength(8)));
  late final form = own(FormCells([email, password]));

  Future<void> login() => form.submit(() async {
    // call your server with email.value and password.value
  });
}

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.of<LoginStore>();
    return Watch(
      (_) => Column(
        children: [
          EditableText(
            controller: s.email.controller,
            focusNode: s.email.focusNode,
            style: const TextStyle(fontSize: 16),
            cursorColor: const Color(0xFF000000),
            backgroundCursorColor: const Color(0xFFCCCCCC),
          ),
          Text(s.email.error.state ?? ''),
          GestureDetector(
            onTap: s.login,
            child: Text(s.form.isSubmitting.state ? 'Wait...' : 'Login'),
          ),
        ],
      ),
    );
  }
}
```

With Material, the error goes to the field the usual way:
`TextField(controller: s.email.controller, decoration: InputDecoration(errorText: s.email.error.state))`.

Choices, all optional:

- `validateOn: ValidateOn.change` (default) checks after every edit.
  `ValidateOn.submit` checks only on `validateNow()` or `form.submit`;
  after a failed check the error then follows each edit until fixed.
- `Validators` has `required`, `email`, `minLength`, `maxLength`,
  `pattern`, `sameAs(otherField)`, `all([...])` (first error wins) and
  `optional(check)` (an empty field passes). An empty text fails the
  checks, so a login form cannot be sent empty.
  Each takes your own message as the last argument, or write any
  `String? Function(String)` yourself.
- `field.isValid` tells whether one field passes right now, without
  showing an error. `field.clearError()` hides it.
- `field.showError('Email already used')` shows an error from the server;
  it goes away when the text changes.
- `form.isDirty` is true while any text differs from the start (ask
  "discard changes?" before leaving); `form.markSaved()` takes the
  current texts as the new start after a save.
- `submit` returns `false` without calling you when a field is bad (the
  first bad field gets focus) or when the last submit is still running;
  `form.isSubmitting` is true meanwhile.

A `TextCell` without `validate` creates nothing extra.

### Translations

`Translations` maps keys to texts per language. The current language is
`Lucia.locale`, a cell holding a tag such as `'en'` or `'pt_BR'`; a
`Watch` that calls the translations rebuilds when it changes.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final t = Translations({
  'en': {
    'hello': 'Hello {name}',
    'items.one': '{n} item',
    'items.other': '{n} items',
  },
  'hi': {'hello': 'नमस्ते {name}'},
});

class Greeting extends StatelessWidget {
  const Greeting({super.key});

  @override
  Widget build(BuildContext context) => Watch(
    (_) => GestureDetector(
      onTap: () => Lucia.locale.value = 'hi',
      child: Text('${t('hello', {'name': 'Asha'})}, ${t.plural('items', 3)}'),
    ),
  );
}
```

- A missing text comes from the base language (`pt_BR` then `pt`), then
  from `fallback:` (default `'en'`), then the key itself is shown.
- `{name}` placeholders are filled from the map you pass. Plurals use
  `key.zero` (optional), `key.one` and `key.other`; `{n}` is the count.
- Flutter's `gen-l10n` keeps working: use `Lucia.locale.value.toLocale()`
  to feed `MaterialApp(locale: ...)` so both follow one setting.
- `Translations(..., locale: myCell)` follows your own cell instead of
  `Lucia.locale`.

## 14. More store tools

*Advanced. Nothing in this section is needed to build an app. It is a toolbox: open it only when the problem in a heading is yours.*

Each tool below is optional. A store that does not use it pays nothing for
it: no extra memory, no extra work when its state changes.

### Clean up what an effect opened: `onCleanup`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

An effect that opens a timer or a subscription should close it before it
runs again. Call `onCleanup` inside the effect. Lucia calls your function
before the next run, and when the effect (or its store) is disposed.

```dart
import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';

class ClockStore extends Store<int> {
  ClockStore() : super(0) {
    effect(() {
      final every = Duration(seconds: speed.value);
      final timer = Timer.periodic(every, (_) => set(state + 1));
      onCleanup(timer.cancel); // runs before the next run and on dispose
    });
  }

  late final speed = own(Cell(1));
}
```

### React to one value with before and after: `listen`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`listen(watch, then)` follows what `watch` reads. When the result changes,
`then` gets the old and the new value. Unlike `effect`, it does not run at
the start. Add `debounce:` to wait until typing stops.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class AuthStore extends Store<String?> {
  AuthStore() : super('ana');
  void logOut() => set(null);
}

class SearchStore extends Store<List<String>> {
  SearchStore(this.auth) : super(const []) {
    listen(() => auth.state, (was, now) {
      if (was != null && now == null) set(const []); // logged out
    });
    listen(
      () => query.value,
      (_, text) => set(['result for $text']),
      debounce: const Duration(milliseconds: 300),
    );
  }

  final AuthStore auth;
  late final query = own(Cell(''));
}
```

Outside a store, `reaction(watch, then)` does the same and returns a
`Disposable`. `untracked(() => ...)` reads stores without following them.

### A value that resets when its source changes: `Linked`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`Linked` is a `Cell` whose value comes from other stores. The user may
change it; when a store it read changes, it is computed again.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class ShirtStore extends Store<String> {
  ShirtStore() : super('blue');

  late final sizes = own(Cell(['S', 'M', 'L']));
  late final size = own(Linked(() => sizes.value.first));
}

void main() {
  final shirt = ShirtStore();
  shirt.size.set('L'); // the user picks L
  shirt.sizes.set(['XS', 'S']); // new sizes: size is back to XS
  print(shirt.size.value); // XS
}
```

### When two values count as the same: `equals`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

A store skips a new value that is `==` to the current one. Give `equals`
to decide yourself, for example by id.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class User {
  User(this.id, this.name);
  final int id;
  final String name;
}

final user = Cell(User(1, 'Ana'), equals: (a, b) => a.id == b.id);
final names = Cell(['a', 'b']);
final count = Derived(
  () => names.value.length,
  equals: (a, b) => a == b,
);
```

### Changed an object in place? Call `notify()`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

If you change a mutable object inside the state (often a model from
another package), the state is still the same object, so nothing is
announced. Call `notify()` after the change.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class Profile {
  String name = '';
}

class ProfileStore extends Store<Profile> {
  ProfileStore() : super(Profile());

  void rename(String name) {
    state.name = name; // same object, changed inside
    notify(); // tell widgets and observers
  }
}

final draft = Cell(Profile());
void edit() {
  draft.value.name = 'Ana';
  draft.notify(); // public on a Cell
}
```

### Hooks on your own store: `StoreHooks`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

Add `with StoreHooks<T>` to a store to override these methods:

| Method | Called |
|---|---|
| `onChange(previous, next)` | after each change |
| `onError(method, error, stackTrace)` | when one of its methods fails |
| `intercept(previous, next)` | before each change: return `next`, a new value, or `previous` to block |
| `equals(previous, next)` | to decide that two states are the same |
| `onActive()` / `onIdle()` | when the first listener arrives / the last one leaves |

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class VolumeStore extends Store<int> with StoreHooks<int> {
  VolumeStore() : super(5);

  void setVolume(int value) => set(value);

  @override
  int intercept(int previous, int next) => next.clamp(0, 10);

  @override
  void onChange(int previous, int next) {
    if (next == 0) track('muted');
  }

  @override
  void onActive() => logger.i('someone is watching the volume');
}
```

### Check or change every store's changes: interceptors

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`Lucia.addInterceptor` sees every change of every store before it
happens. Return `next` to allow it, another value to change it, or
`previous` to block it. It returns a `Disposable` that removes it.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

void main() {
  final count = Cell(0);
  final stop = Lucia.addInterceptor(
    (store, previous, next) => next is int && next < 0 ? previous : next,
  );
  count.set(-1); // blocked
  print(count.value); // 0
  stop.dispose();
}
```

### Hear every action, also when it changes nothing: `onAction`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

An observer's `onAction(store, name, data)` is called when an `action(...)`
starts. Use it for analytics on a "refresh" that found nothing new.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class ActionLog extends LuciaObserver {
  final names = <String>[];

  @override
  void onAction(Readable<Object?>? store, String name, Object? data) =>
      names.add(name);
}

void main() {
  final log = ActionLog();
  Lucia.observer = log;
  Lucia.action('refresh', () {});
  print(log.names); // [refresh]
}
```

### One rule for all async actions: `Lucia.defaultConcurrency`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

When an async `action` is called again before the first call finished,
both run at the same time. Set one rule for the whole app instead:
`sequential` (one after another), `droppable` (ignore the new call) or
`restartable` (only the newest call may change state).

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class SaveStore extends Store<int> {
  SaveStore() : super(0);

  Future<void> save() => action('save', () async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    set(state + 1);
  });
}

Future<void> main() async {
  Lucia.defaultConcurrency = Concurrency.sequential;
  final store = SaveStore();
  await Future.wait([store.save(), store.save()]); // run one after another
  print(store.state); // 2
}
```

### Animate list changes: `onChange` on lists, sets and maps

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`ListCell.onChange` tells you what each change did: where (`index`), what
was taken out (`removed`) and what was put in (`added`). That is what an
`AnimatedList` needs. `SetCell` and `MapCell` have `onChange` too.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

void main() {
  final todos = ListCell<String>(['milk']);
  final stop = todos.onChange((change) {
    if (change.kind == ChangeKind.insert) {
      print('inserted ${change.added} at ${change.index}');
    }
  });
  todos.add('bread'); // inserted [bread] at 1
  stop.dispose();
}
```

### Skip some states in undo: `keepInHistory`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class Editor extends Store<String> with Undo<String> {
  Editor() : super('');

  void type(String text) => set(text);

  @override
  bool keepInHistory(String state) => state != 'saving…'; // undo skips it
}
```

### Keep a store a little longer: `keepFor`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

With `autoDispose`, a `StoreRef` store is disposed as soon as nothing
watches it. `keepFor` keeps it for a while first, so going back to a screen
within that time shows the same data without loading again.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class ProductStore extends Store<List<String>> {
  ProductStore() : super(const []);
}

final products = StoreRef(
  ProductStore.new,
  keepFor: const Duration(minutes: 1),
);
```

### Make anything readable like a store: `Source` and `Atom`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`Source` wraps a value from outside Lucia (a sensor, a platform channel,
another package). `read` gets the value; `subscribe` starts listening and
returns a function that stops. Lucia subscribes only while something
reads the source. `Atom` is the lowest-level piece for your own
observable classes: call `reportRead()` when read and `reportChanged()`
after a change.

```dart
import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';

final ticks = StreamController<int>.broadcast();
var lastTick = 0;

final tick = Source<int>(
  read: () => lastTick,
  subscribe: (changed) {
    final sub = ticks.stream.listen((value) {
      lastTick = value;
      changed();
    });
    return sub.cancel;
  },
);

final doubled = Derived(() => tick.state * 2);
```

### A queue that is a store: `QueueCell`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`QueueCell` is a `Queue` (add and remove at both ends, fast) that is also a
store. Each call is one change, like `ListCell`.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

void main() {
  final jobs = QueueCell<String>();
  jobs.add('upload'); // at the back
  jobs.addFirst('urgent'); // at the front
  print(jobs.removeFirst()); // urgent
  print(jobs.length); // 1
}
```

### Make a store again when another changes: `DerivedStore`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`DerivedStore` makes an object from other stores and makes it again when
one of them changes. The old object is disposed first. Use it for a store
that belongs to one user, one id or one setting.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class CartStore extends Store<List<String>> {
  CartStore(this.user) : super(const []);
  final String? user;
}

final auth = Cell<String?>('ana');
final cart = DerivedStore(() => CartStore(auth.value));

void main() {
  print(cart.state.user); // ana
  auth.set('ben'); // the old CartStore is disposed
  print(cart.state.user); // ben: a new CartStore
}
```

### Two stores of the same type: `tag`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

A `Scope` finds stores by type, so it normally holds one of each type.
Give a `StoreRef` a `tag` to keep a second one of the same type next to
the first. Read it through its `StoreRef`.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const []);
}

final cart = StoreRef(CartStore.new);
final wishlist = StoreRef(CartStore.new, tag: 'wishlist');

class ShopPage extends StatelessWidget {
  const ShopPage({super.key});

  @override
  Widget build(BuildContext context) => Scope(
    create: [cart.create, wishlist.create],
    child: Builder(
      builder: (context) => Watch(
        (context) => Text(
          'cart ${cart.of(context).state.length}, '
          'wishlist ${wishlist.of(context).state.length}',
        ),
      ),
    ),
  );
}
```

### One rule for one action: `concurrency:`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`action(..., concurrency: ...)` sets the rule for that action only. It
wins over `Lucia.defaultConcurrency`.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class SaveStore extends Store<int> {
  SaveStore() : super(0);

  // A second tap while saving gets the first save's result.
  Future<void> save() => action('save', () async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    set(state + 1);
  }, concurrency: Concurrency.droppable);
}
```

### Replay a saved session: `TransitionLog.fromJson`

*Advanced. You do not need this to start. Skip it until you meet the problem it solves.*

`TransitionLog.toJson()` exports what happened. `TransitionLog.fromJson`
reads it back, matching stores by their `label` (or type name), so you can
step through a user's session with `jumpTo`.

```dart
import 'dart:convert';

import 'package:flutter_lucia/flutter_lucia.dart';

void main() {
  final count = Cell(0, label: 'count');
  Lucia.log = TransitionLog();
  count.set(1);
  count.set(2);
  final saved = jsonEncode(Lucia.log!.toJson());

  final replay = TransitionLog.fromJson(
    jsonDecode(saved) as List<Object?>,
    stores: [count],
  );
  replay.jumpTo(0);
  print(count.value); // 1
  replay.resume();
}
```

In debug builds, a `Derived` that reads no store logs a warning: it could
never change, so it is usually a mistake.

## Troubleshooting: what Lucia's messages mean

In debug builds Lucia watches for the most common mistakes and says, in
plain words, what happened and what to do. These checks run only in debug
builds (inside `assert`): profile and release builds do not check and pay
nothing. Warnings go through `Lucia.logger`, so they follow its log level,
and each one is shown once per store type.

**"X was read while building a widget, but not inside Watch, so this
screen will not update when X changes."** A widget's `build` read a store
(`cell.value`, `store.state`, `store.select(...)`) with no `Watch` around
it. The screen shows the value once and never again. Wrap the part that
shows it: `Watch((context) => Text('${cell.value}'))`. If you meant to read
it only once, use `cell.peek` / `store.peek`, which never subscribes and
never warns. Reads in `initState`, in button callbacks, inside `Watch`,
`React`, `Scope.watch` or a `Derived`, in a `ValueListenableBuilder` over
`store.listenable`, and in a widget that listens with `addListener` do not
warn.

**"X was changed while the screen was being built. Change it in a button
press (onTap, onPressed) or in initState, not inside build."** A `build`
method (or a `Watch` builder) called `set`, `update` or a store method that
changes state. `build` can run many times, at any moment; changing state
there causes extra rebuilds or loops. Change it in a callback, in
`initState`, or in the store's `onReady`.

**"X was changed after it was disposed, so nothing happened."** Something
still running after its screen closed (a `Timer`, a stream subscription, a
plain `Future`) changed a store that its `Scope` already disposed. Cancel it
in `dispose`, or start the work with a store task (`restartable`,
`droppable`, `sequential`, ...): Lucia cancels those itself when the store
is disposed, so their late changes stay silent.

**"no Scope above this widget provides X. A Scope that provides X is below
this widget, not above it."** The `Scope` was built in the same widget's
`build` that reads it, so that widget's `context` sits beside the Scope,
not under it. This happens most often in a callback such as `onPressed`
that uses the outer `context`. Move the code that reads X into a child
widget or a `Builder`, or use `Scope.watch(X.new, (x) => ...)`. Without a
Scope anywhere the message is just "Add Scope(create: [X.new], child: ...)
above it."

**"X.method changed state. Lucia.actionRule requires changes inside a
named action."** You turned on `Lucia.actionRule` (warn or required) and a
change happened without a name. Wrap it: `action('method', () => ...)`
inside a store, or `Lucia.action('name', () => ...)` outside one.

## Limits

- Method names come from stack traces: on in debug builds,
  off in profile and release (`Lucia.captureMethodNames`). Obfuscated builds show
  `<unknown>`.
- Errors reach the observer when thrown inside `update`, a task, `load` or
  a `Mutation`. An exception thrown directly in a plain method is a normal
  Dart exception.
- `context.of<T>()` without a `Scope` providing `T` is a runtime error
  with a clear message; `StoreRef.of(context)` cannot fail that way.
- `FileStorage` uses `dart:io`; on the web use `WebStorage` (browser
  `localStorage`, about 5 MB, readable by scripts of the site: wrap it in
  `CipherStorage` for secrets). Lucia ships no cipher: you bring one.

---

**Where next:** [Cookbook](cookbook.md) · [Start](start.md) · [All of Lucia](../README.md)
