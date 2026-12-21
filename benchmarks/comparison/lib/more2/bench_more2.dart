// State-only speed for async_redux and states_rebuilder, in the style of
// bench/core.dart (plain, derived: 200 000 updates, one listener) and
// bench/collections.dart (10 000 appends to a 10 000-item list).
//
// flutter_hooks has no row: hooks only exist inside a widget's build, and
// its state holder (useState / useValueNotifier) is a plain ValueNotifier.
import 'dart:async' show unawaited;

import 'package:async_redux/async_redux.dart' as ar;
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:states_rebuilder/states_rebuilder.dart' show DependsOn, RM;

import '../bench/collections.dart' as coll show lucia, n, seed;
import '../bench/core.dart' as core show lucia, luciaPlain, n;

// ---- plain: basic holder + listener, derived value by hand ----

class SetCount extends ar.ReduxAction<int> {
  SetCount(this.value);
  final int value;

  @override
  int reduce() => value;
}

Future<int> asyncReduxPlain() async {
  final store = ar.Store<int>(initialState: 0, syncStream: true);
  var sink = 0;
  final sub = store.onChange.listen((_) => sink++);
  for (var i = 1; i <= core.n; i++) {
    store.dispatchSync(SetCount(i));
    sink += store.state * 2; // selectors by hand
  }
  await sub.cancel();
  store.shutdown();
  return sink;
}

Future<int> statesRebuilderPlain() async {
  final count = RM.inject(() => 0);
  var sink = 0;
  final stop = count.addObserver(listener: (_) => sink++);
  for (var i = 1; i <= core.n; i++) {
    count.state = i;
    sink += count.state * 2;
  }
  stop();
  count.dispose();
  return sink;
}

// ---- derived: a value that recomputes by itself ----
// async_redux has none (selectors are plain functions, cached by hand).

Future<int> statesRebuilderDerived() async {
  final count = RM.inject(() => 0);
  final doubled = RM.inject<int>(
    () => count.state * 2,
    dependsOn: DependsOn({count}),
  );
  doubled.state; // created lazily: read once so it follows count from i = 1
  var sink = 0;
  final stop = doubled.addObserver(listener: (_) => sink++);
  for (var i = 1; i <= core.n; i++) {
    count.state = i;
    sink += doubled.state;
  }
  stop();
  doubled.dispose();
  count.dispose();
  return sink;
}

// ---- collections: each library's idiomatic list ----

class Append extends ar.ReduxAction<IList<int>> {
  Append(this.value);
  final int value;

  // IList from fast_immutable_collections, the list async_redux recommends
  // (by the same author): immutable, but adds without a full copy.
  @override
  IList<int> reduce() => state.add(value);
}

Future<int> asyncReduxCollection() async {
  final store = ar.Store<IList<int>>(
    initialState: IList(coll.seed),
    syncStream: true,
  );
  var sink = 0;
  final sub = store.onChange.listen((_) => sink++);
  for (var i = 0; i < coll.n; i++) {
    store.dispatchSync(Append(i));
    sink += store.state.length;
  }
  await sub.cancel();
  store.shutdown();
  return sink;
}

Future<int> statesRebuilderCollection() async {
  // setState changing the list in place: the mutator returns nothing, so
  // states_rebuilder treats the state as mutable and notifies. (Returning the
  // same list would be read as an unchanged immutable state: no notify.)
  final items = RM.inject(() => List<int>.of(coll.seed));
  var sink = 0;
  final stop = items.addObserver(listener: (_) => sink++);
  for (var i = 0; i < coll.n; i++) {
    unawaited(
      items.setState((s) {
        s.add(i);
        return null;
      }),
    );
    sink += items.state.length;
  }
  stop();
  items.dispose();
  return sink;
}

final plainRow = <String, Future<int> Function()>{
  'Lucia': core.luciaPlain,
  'async_redux': asyncReduxPlain,
  'states_rebuilder': statesRebuilderPlain,
};

final derivedRow = <String, Future<int> Function()>{
  'Lucia': core.lucia,
  'states_rebuilder': statesRebuilderDerived,
};

final collectionRow = <String, Future<int> Function()>{
  'Lucia': coll.lucia,
  'async_redux': asyncReduxCollection,
  'states_rebuilder': statesRebuilderCollection,
};
