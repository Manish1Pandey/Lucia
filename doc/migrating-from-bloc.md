<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Moving from BLoC to Lucia</h1>

<p align="center"><b>From BLoC to Lucia: a mapping table and side-by-side code.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Migration-7A3E9D?style=flat" alt="Migration"> <img src="https://img.shields.io/badge/read-3%20min-1C3C3C" alt="3 min read"></p>

---

**Contents**

- [Mapping](#mapping)
- [Side by side: a search screen](#side-by-side-a-search-screen)
- [Side by side: the widget](#side-by-side-the-widget)
- [Side by side: a test](#side-by-side-a-test)
- [Things to watch when migrating](#things-to-watch-when-migrating)

Lucia keeps what BLoC teams rely on:
- only the store can change its state, and the analyzer enforces it;
- every change is recorded with its cause;
- tests have no widgets;
- a DevTools panel.

What Lucia drops is the event classes, the state classes for loading and
error, and the extra packages for concurrency.

You can migrate one feature at a time: BLoC and Lucia work side by side in
the same app.

## Mapping

| BLoC | Lucia |
|---|---|
| `Bloc<Event, State>` / `Cubit<State>` | `Store<State>`: methods instead of events |
| `emit(state)` | `set(state)` / `update((s) => ...)` (protected: store only) |
| Event classes + `on<Event>` | A method per action |
| `transformer: restartable()` | `restartable(method, () async {...})` |
| `transformer: droppable()` / `sequential()` | `droppable(...)` / `sequential(...)` |
| Debounce via `stream_transform` | `debounced(method, duration, ...)` |
| Loading / success / failure state classes | `AsyncStore<T>` with `Async<T>` |
| `BlocProvider` / `MultiBlocProvider` | `Scope(create: [A.new, B.new])` |
| `BlocProvider.value` | `Scope.value(values: [store])` |
| `context.read<B>()` | `context.of<B>()` |
| `BlocBuilder` / `context.watch` | `Watch((context) => ...)` |
| `BlocSelector` / `buildWhen` | `store.select((s) => s.field)` inside `Watch` |
| `BlocListener` (`listenWhen`) | `React(watch:, when:, then:, child:)` |
| `BlocConsumer` | `React` around a `Watch` |
| `BlocObserver` | `LuciaObserver` (`Lucia.observer = ...`) |
| `onTransition` log | `Transition` with the method name, plus `Lucia.log` |
| `hydrated_bloc` | `with Persist<T>` |
| `replay_bloc` | `with Undo<T>` |
| `bloc_test` (`build`, `seed`, `act`, `wait`, `skip`, `expect`, `errors`, `verify`) | `storeTest` with the same options |
| `whenListen` (mocking states) | `whenStates(store, [...])` |
| `bloc` without Flutter | `lucia` without Flutter |

## Side by side: a search screen

The same behaviour: debounced search, latest result wins, loading and
error states.

**BLoC** (for comparison; needs the `flutter_bloc` and `stream_transform` packages, so it is not compiled with Lucia's docs)

```dart bloc
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:stream_transform/stream_transform.dart';

abstract interface class SearchApi {
  Future<List<String>> search(String query);
}

sealed class SearchEvent {}

final class QueryChanged extends SearchEvent {
  QueryChanged(this.query);
  final String query;
}

sealed class SearchState {}

final class SearchIdle extends SearchState {}

final class SearchLoading extends SearchState {}

final class SearchResults extends SearchState {
  SearchResults(this.items);
  final List<String> items;
}

final class SearchFailure extends SearchState {
  SearchFailure(this.error);
  final Object error;
}

class SearchBloc extends Bloc<SearchEvent, SearchState> {
  SearchBloc(this.api) : super(SearchIdle()) {
    on<QueryChanged>(_onQuery, transformer: _debounceRestartable());
  }

  final SearchApi api;

  Future<void> _onQuery(QueryChanged event, Emitter<SearchState> emit) async {
    emit(SearchLoading());
    try {
      emit(SearchResults(await api.search(event.query)));
    } catch (error) {
      emit(SearchFailure(error));
    }
  }
}

// Debounce, then switch to the newest event (official recipe).
EventTransformer<E> _debounceRestartable<E>() => (events, mapper) => events
    .debounce(const Duration(milliseconds: 300))
    .switchMap(mapper);
```

**Lucia**

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

abstract interface class SearchApi {
  Future<List<String>> search(String query);
}

class SearchStore extends AsyncStore<List<String>> {
  SearchStore(this.api) : super.data(const []);

  final SearchApi api;

  Future<void> type(String query) => debounced(
      type, const Duration(milliseconds: 300), () => load(() => api.search(query)));
}
```

The BLoC version needs one class per event and per state, and the
`stream_transform` package for the debounce and restart pipeline. The
Lucia version is one class.
Loading, error and "keep previous results while loading" are built into
`AsyncStore`.

## Side by side: the widget

**BLoC** (for comparison; not compiled with Lucia's docs)

```dart bloc
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class CounterCubit extends Cubit<int> {
  CounterCubit() : super(0);
  void increment() => emit(state + 1);
}

Widget counter() => BlocProvider(
      create: (_) => CounterCubit(),
      child: BlocBuilder<CounterCubit, int>(
        builder: (context, count) => GestureDetector(
          onTap: () => context.read<CounterCubit>().increment(),
          child: Text('$count'),
        ),
      ),
    );
```

**Lucia**

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);
  void increment() => set(state + 1);
}

Widget counter() => Scope(
      create: [CounterStore.new],
      child: Watch((context) => GestureDetector(
            onTap: context.of<CounterStore>().increment,
            child: Text('${context.of<CounterStore>().state}'),
          )),
    );
```

## Side by side: a test

**bloc_test** (shown for comparison; needs the `bloc_test` package)

```text
blocTest<CounterCubit, int>('increments',
    build: CounterCubit.new,
    seed: () => 10,
    act: (cubit) => cubit.increment(),
    expect: () => [11]);
```

**Lucia**

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);
  void increment() => set(state + 1);
}

void main() {
  storeTest<CounterStore>('increments',
      build: CounterStore.new,
      seed: () => 10,
      act: (s) => s.increment(),
      expect: [11]);
}
```

## Things to watch when migrating

- **Events as audit trail.** BLoC records every event object. Lucia
  records every change with the method name that made it (`Transition`),
  and `Lucia.log` keeps them for export and time travel. Method arguments
  are not recorded; put what matters into the state.
- **`emit` after close.** In BLoC this throws. In Lucia, `set` after
  `dispose` is ignored, and a cancelled task cannot change state.
- **Streams.** A BLoC is a `Stream`. A Lucia store is not, but
  `store.stream` gives one. In widgets use `Watch`, or `store.listenable`
  (a `ValueListenable`).

---

**Where next:** [Your first 5 minutes](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
