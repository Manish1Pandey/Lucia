// Rows 15 and 16, floor-free method: the same loops as core.dart (plain row)
// and collections.dart, with one change made identically for every
// library: the listener counts into its own variable (`calls`) instead of
// the loop's `sink`. In the original loops the listener and the loop add
// to one captured variable, so every update waits for the previous
// store of that variable to be read back (a store-load chain through
// memory); that chain costs the same for every library and hides the
// difference between them. Each function returns `sink + calls`, the same
// total as the original loop.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get/get.dart';
import 'package:mobx/mobx.dart' as mobx show Action, ObservableList, Observable, reaction;
import 'package:redux/redux.dart' as redux;
import 'package:signals_flutter/signals_flutter.dart'
    as sig
    show effect, listSignal, signal;

import 'collections.dart' as coll;
import 'core.dart' as core;

// ---- plain row (200 000 updates, value * 2 by hand) ----

Future<int> luciaPlain2() async {
  final count = Cell(0);
  var sink = 0, calls = 0;
  count.addListener(() => calls++);
  for (var i = 1; i <= core.n; i++) {
    count.set(i);
    sink += count.state * 2;
  }
  return sink + calls;
}

Future<int> luciaLeanPlain2() async {
  final count = LeanIntCell(0);
  var sink = 0, calls = 0;
  count.addListener(() => calls++);
  for (var i = 1; i <= core.n; i++) {
    count.set(i);
    sink += count.value * 2;
  }
  return sink + calls;
}

Future<int> riverpodPlain2() async {
  final counter = NotifierProvider<core.Counter, int>(core.Counter.new);
  final container = ProviderContainer();
  var sink = 0, calls = 0;
  container.listen(counter, (_, _) => calls++);
  final notifier = container.read(counter.notifier);
  for (var i = 1; i <= core.n; i++) {
    notifier.set(i);
    sink += container.read(counter) * 2;
  }
  container.dispose();
  return sink + calls;
}

Future<int> blocPlain2() async {
  final cubit = core.CounterCubit();
  var sink = 0, calls = 0;
  final sub = cubit.stream.listen((_) => calls++);
  for (var i = 1; i <= core.n; i++) {
    cubit.set(i);
    sink += cubit.state * 2;
  }
  await Future<void>.delayed(Duration.zero); // deliver queued stream events
  await sub.cancel();
  await cubit.close();
  return sink + calls;
}

Future<int> getxPlain2() async {
  final count = 0.obs;
  var sink = 0, calls = 0;
  final worker = ever<int>(count, (_) => calls++);
  for (var i = 1; i <= core.n; i++) {
    count.value = i;
    sink += count.value * 2;
  }
  await Future<void>.delayed(Duration.zero);
  worker.dispose();
  return sink + calls;
}

Future<int> providerPlain2() async {
  final model = core.CounterModel();
  var sink = 0, calls = 0;
  model.addListener(() => calls++);
  for (var i = 1; i <= core.n; i++) {
    model.set(i);
    sink += model.value * 2;
  }
  model.dispose();
  return sink + calls;
}

Future<int> mobxPlain2() async {
  final count = mobx.Observable(0);
  final set = mobx.Action((int v) => count.value = v);
  var sink = 0, calls = 0;
  final stop = mobx.reaction((_) => count.value, (_) => calls++);
  for (var i = 1; i <= core.n; i++) {
    set([i]);
    sink += count.value * 2;
  }
  stop();
  return sink + calls;
}

Future<int> signalsPlain2() async {
  final count = sig.signal(0);
  var sink = 0, calls = -1; // an effect also runs once when created
  final stop = sig.effect(() {
    count.value;
    calls++;
  });
  for (var i = 1; i <= core.n; i++) {
    count.value = i;
    sink += count.value * 2;
  }
  stop();
  return sink + calls;
}

Future<int> reduxPlain2() async {
  final store = redux.Store<int>(
    (_, action) => action as int,
    initialState: 0,
    syncStream: true,
  );
  var sink = 0, calls = 0;
  final sub = store.onChange.listen((_) => calls++);
  for (var i = 1; i <= core.n; i++) {
    store.dispatch(i);
    sink += store.state * 2;
  }
  await sub.cancel();
  await store.teardown();
  return sink + calls;
}

/// Plain row, floor-free method; Lucia's lean entry is [luciaLeanPlain2].
final plainRow2 = <String, Future<int> Function()>{
  'Lucia': luciaPlain2,
  'Riverpod': riverpodPlain2,
  'BLoC': blocPlain2,
  'GetX': getxPlain2,
  'Provider': providerPlain2,
  'MobX': mobxPlain2,
  'signals': signalsPlain2,
  'Redux': reduxPlain2,
};

// ---- collections (10 000 items, then 10 000 appends, length read) ----

Future<int> luciaColl2() async {
  final items = ListCell<int>(coll.seed);
  var sink = 0, calls = 0;
  items.addListener(() => calls++);
  for (var i = 0; i < coll.n; i++) {
    items.add(i);
    sink += items.length;
  }
  return sink + calls;
}

Future<int> luciaIntColl2() async {
  final items = IntListCell(coll.seed);
  var sink = 0, calls = 0;
  items.addListener(() => calls++);
  for (var i = 0; i < coll.n; i++) {
    items.add(i);
    sink += items.length;
  }
  return sink + calls;
}

Future<int> riverpodColl2() async {
  final provider = NotifierProvider<coll.Items, List<int>>(coll.Items.new);
  final container = ProviderContainer();
  var sink = 0, calls = 0;
  container.listen(provider, (_, _) => calls++);
  final notifier = container.read(provider.notifier);
  for (var i = 0; i < coll.n; i++) {
    notifier.add(i);
    sink += container.read(provider).length;
  }
  container.dispose();
  return sink + calls;
}

Future<int> blocColl2() async {
  final cubit = coll.ItemsCubit();
  var sink = 0, calls = 0;
  final sub = cubit.stream.listen((_) => calls++);
  for (var i = 0; i < coll.n; i++) {
    cubit.add(i);
    sink += cubit.state.length;
  }
  await Future<void>.delayed(Duration.zero);
  await sub.cancel();
  await cubit.close();
  return sink + calls;
}

Future<int> getxColl2() async {
  final items = List<int>.of(coll.seed).obs;
  var sink = 0, calls = 0;
  final worker = ever<List<int>>(items, (_) => calls++);
  for (var i = 0; i < coll.n; i++) {
    items.add(i);
    sink += items.length;
  }
  await Future<void>.delayed(Duration.zero);
  worker.dispose();
  return sink + calls;
}

Future<int> providerColl2() async {
  final model = coll.ItemsModel();
  var sink = 0, calls = 0;
  model.addListener(() => calls++);
  for (var i = 0; i < coll.n; i++) {
    model.add(i);
    sink += model.items.length;
  }
  model.dispose();
  return sink + calls;
}

Future<int> mobxColl2() async {
  final items = mobx.ObservableList<int>.of(coll.seed);
  final add = mobx.Action(items.add);
  var sink = 0, calls = 0;
  final stop = mobx.reaction((_) => items.length, (_) => calls++);
  for (var i = 0; i < coll.n; i++) {
    add([i]);
    sink += items.length;
  }
  stop();
  return sink + calls;
}

Future<int> signalsColl2() async {
  final items = sig.listSignal<int>(List<int>.of(coll.seed));
  var sink = 0, calls = -1; // the effect runs once when created
  final stop = sig.effect(() {
    items.length;
    calls++;
  });
  for (var i = 0; i < coll.n; i++) {
    items.add(i);
    sink += items.length;
  }
  stop();
  return sink + calls;
}

Future<int> reduxColl2() async {
  final store = redux.Store<List<int>>(
    (state, action) => [...state, action as int],
    initialState: coll.seed,
    syncStream: true,
  );
  var sink = 0, calls = 0;
  final sub = store.onChange.listen((_) => calls++);
  for (var i = 0; i < coll.n; i++) {
    store.dispatch(i);
    sink += store.state.length;
  }
  await sub.cancel();
  await store.teardown();
  return sink + calls;
}

/// Collections, floor-free method; Lucia's int list is [luciaIntColl2].
final collectionRow2 = <String, Future<int> Function()>{
  'Lucia': luciaColl2,
  'Riverpod': riverpodColl2,
  'BLoC': blocColl2,
  'GetX': getxColl2,
  'Provider': providerColl2,
  'MobX': mobxColl2,
  'signals': signalsColl2,
  'Redux': reduxColl2,
};
