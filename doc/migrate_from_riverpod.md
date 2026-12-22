<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Moving from Riverpod to Lucia</h1>

<p align="center"><b>From Riverpod to Lucia: a mapping table and side-by-side code.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Migration-7A3E9D?style=flat" alt="Migration"> <img src="https://img.shields.io/badge/read-3%20min-1C3C3C" alt="3 min read"></p>

---

**Contents**

- [Mapping](#mapping)
- [Side by side: a filtered list](#side-by-side-a-filtered-list)
- [Testing with overrides](#testing-with-overrides)
- [What to watch for](#what-to-watch-for)

Riverpod users keep what they like: values declared once at the top
level, families, auto-dispose, overrides in tests, `AsyncValue`-style
loading and errors, and no "not found" errors. What changes: no code
generation and no `ref` threading. A store is a class with state and
methods; a widget follows whatever it reads inside `Watch`.

You can migrate one provider at a time: Riverpod and Lucia run side by
side.

## Mapping

| Riverpod | Lucia |
|---|---|
| `Provider((ref) => Repo())` | a plain object, or `StoreRef(Repo.new)` |
| `StateProvider` | `Cell<T>` (or `StoreRef(() => Cell(0))`) |
| `NotifierProvider` / `@riverpod class` | `StoreRef(MyStore.new)` with `class MyStore extends Store<S>` |
| `AsyncNotifierProvider` / `FutureProvider` | `AsyncStore<T>` with `load(...)`, or `AsyncCell<T>` |
| `FutureProvider` that `ref.watch`es an input | `AsyncDerived(() => input.state, fetch)` |
| `StreamProvider` | `AsyncCell.stream(() => stream)` or `listenTo(stream)` |
| `.family` | `StoreRef.family(MyStore.new)` (key: any `==` value, records too) |
| `.autoDispose`, `ref.keepAlive()`, cache for a while | `autoDispose: true`, `keepFor: Duration(...)` |
| `ref.watch(p)` in a widget | `p.of(context).state` inside `Watch` / `WatchWidget` |
| `ref.read(p)` | `p.read()` (no context) or `p.of(context)` |
| `ref.watch(p.select((s) => s.x))` | `store.select((s) => s.x)` inside `Watch` |
| `ref.listen` | `React(watch:, then:, child:)` in widgets, `listen(...)` in stores |
| `ref.invalidate(p)` / `ref.refresh(p)` | `p.reset()` / `reload()` on an `AsyncCell` or `AsyncDerived` (your own method, such as `refresh()`, on an `AsyncStore`) |
| `ref.onDispose` | `own(resource)`, `onCleanup(...)` in effects |
| `ConsumerWidget` / `Consumer` | `WatchWidget` / `Watch` |
| `ProviderScope(overrides: [...])` in tests | `tester.pumpWithStores(widget, stores: [fake])`, or `Scope.override(refs: [p.overrideWith(fake)])` |
| `ProviderContainer` in unit tests | construct the store: `MyStore(fakeApi)` |
| `ProviderObserver` | `LuciaObserver` (`Lucia.observer = ...`) |
| `AsyncValue.when(skipLoadingOnRefresh:)` | `state.when(keepData: true, ...)`, or `AsyncRefresh(store, data: ...)` for a whole pull-to-refresh list |
| `AsyncValue.guard` | `Async.guard` |
| experimental `persist` | `with Persist<T>`, `PersistedAsyncStore` |
| experimental mutations | `Mutation<T>` (`runOptimistic` for optimistic updates) |
| query-style caching with invalidation | `CachedQuery` (stale times, polling, refetch on resume) |
| `riverpod_lint` | `lucia_lint` (lints, quick fixes, "Wrap with Watch") |

## Side by side: a filtered list

**Riverpod** (for comparison; needs `flutter_riverpod`, so it is not compiled with Lucia's docs)

```dart riverpod
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final filterProvider = StateProvider<String>((ref) => '');

final todosProvider = FutureProvider<List<String>>((ref) async {
  final filter = ref.watch(filterProvider);
  final all = await fetchTodos();
  return [for (final t in all) if (t.contains(filter)) t];
});

Future<List<String>> fetchTodos() async => ['milk', 'bread'];

class Todos extends ConsumerWidget {
  const Todos({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(todosProvider).when(
        loading: () => const Text('Loading'),
        error: (e, _) => Text('$e'),
        data: (items) => Text(items.join(', ')),
      );
}
```

**Lucia**

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Future<List<String>> fetchTodos() async => ['milk', 'bread'];

class TodoStore extends Store<String> {
  TodoStore() : super(''); // the filter

  void filter(String text) => set(text);

  // Fetched again whenever the filter changes; the newest filter wins.
  late final todos = own(
    AsyncDerived(() => state, (String filter) async {
      final all = await fetchTodos();
      return [for (final t in all) if (t.contains(filter)) t];
    }),
  );
}

final todoStore = StoreRef(TodoStore.new, autoDispose: true);

class Todos extends WatchWidget {
  const Todos({super.key});

  @override
  Widget build(BuildContext context) =>
      todoStore.of(context).todos.state.when(
        loading: () => const Text('Loading'),
        error: (e) => Text('$e'),
        data: (items) => Text(items.join(', ')),
      );
}
```

## Testing with overrides

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

class CounterStore extends Store<int> {
  CounterStore([super.initial = 0]);
  void increment() => set(state + 1);
}

final counter = StoreRef(CounterStore.new);

class CounterText extends StatelessWidget {
  const CounterText({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Watch((context) => Text('${counter.of(context).state}')),
  );
}

void main() {
  test('a store is a plain object', () {
    final store = CounterStore()..increment();
    expect(store.state, 1);
  });

  testWidgets('replace the StoreRef with a test store', (tester) async {
    await tester.pumpWithStores(const CounterText(), stores: [CounterStore(41)]);
    expect(find.text('41'), findsOneWidget);
  });
}
```

## What to watch for

- There is no `ref`: a store that needs another store takes it in its
  constructor (`StoreRef(() => CartStore(auth.read()))`).
- Families take one key; use a record for several values:
  `StoreRef.family((({String id, int page}) k) => ...)`.
- See [the guide](guide.md) for `StoreRef`, families and `AsyncStore`.

---

**Where next:** [Your first 5 minutes](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
